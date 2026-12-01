import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../models/compound_model.dart';
import '../models/irrigation_event_model.dart';
import '../models/tree_model.dart';
import '../services/weather_service.dart';
import 'irrigation_hub.dart';
import 'mock_data.dart';

/// ============================================================
/// المرحلة 2 (الري): المحابس، المواسير، جدول الري، احتياج المية (ET)،
/// "لو رويت"، وإعادة تشغيل آخر 24 ساعة.
///
/// Firestore (مشترك للشركة):
///   valves/{id}     {name, lat, lon, zoneId, flowLpm?}
///   pipes/{id}      {valveId, points:[{lat,lon}], diameterMm?}
///   schedules/{id}  {zoneId, zoneName, times:['06:00'], days:[1..7],
///                    durationMinutes, enabled, smartEt}
///
/// فتح محبس = أمر ري لمنطقته (نفس طريق الـ ESP32 الحالي، من غير تغيير).
/// ============================================================

class Valve {
  final String id;
  final String name;
  final double lat;
  final double lon;
  final String zoneId;
  final double? flowLpm;

  const Valve({
    required this.id,
    required this.name,
    required this.lat,
    required this.lon,
    required this.zoneId,
    this.flowLpm,
  });

  factory Valve.fromJson(String id, Map<String, dynamic> j) => Valve(
        id: id,
        name: (j['name'] as String?) ?? 'Valve',
        lat: (j['lat'] as num).toDouble(),
        lon: (j['lon'] as num).toDouble(),
        zoneId: (j['zoneId'] as String?) ?? '',
        flowLpm: (j['flowLpm'] as num?)?.toDouble(),
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'lat': lat,
        'lon': lon,
        'zoneId': zoneId,
        if (flowLpm != null) 'flowLpm': flowLpm,
      };
}

class Pipe {
  final String id;
  final String valveId;
  final List<CompoundPoint> points;

  const Pipe({required this.id, required this.valveId, required this.points});

  factory Pipe.fromJson(String id, Map<String, dynamic> j) => Pipe(
        id: id,
        valveId: (j['valveId'] as String?) ?? '',
        points: [
          for (final p in (j['points'] as List? ?? const []))
            CompoundPoint(((p as Map)['lat'] as num).toDouble(),
                (p['lon'] as num).toDouble()),
        ],
      );

  double get lengthMeters {
    var m = 0.0;
    for (var i = 1; i < points.length; i++) {
      m += CompoundModel.distanceMeters(points[i - 1].lat, points[i - 1].lon,
          points[i].lat, points[i].lon);
    }
    return m;
  }
}

class IrrigationSchedule {
  final String id;
  final String zoneId;
  final String zoneName;
  final List<String> times; // 'HH:mm' بتوقيت الجهاز
  final List<int> days; // 1 = الاتنين ... 7 = الحد (DateTime.weekday)
  final int durationMinutes;
  final bool enabled;
  final bool smartEt; // يعدّل المدة حسب التبخر، ويأجّل لو فيه مطر

  const IrrigationSchedule({
    required this.id,
    required this.zoneId,
    required this.zoneName,
    required this.times,
    required this.days,
    required this.durationMinutes,
    this.enabled = true,
    this.smartEt = true,
  });

  factory IrrigationSchedule.fromJson(String id, Map<String, dynamic> j) =>
      IrrigationSchedule(
        id: id,
        zoneId: (j['zoneId'] as String?) ?? '',
        zoneName: (j['zoneName'] as String?) ?? 'Zone',
        times: [for (final t in (j['times'] as List? ?? const [])) '$t'],
        days: [
          for (final d in (j['days'] as List? ?? const []))
            if (d is num) d.toInt()
        ],
        durationMinutes: (j['durationMinutes'] as num?)?.toInt() ?? 10,
        enabled: (j['enabled'] as bool?) ?? true,
        smartEt: (j['smartEt'] as bool?) ?? true,
      );

  Map<String, dynamic> toJson() => {
        'zoneId': zoneId,
        'zoneName': zoneName,
        'times': times,
        'days': days,
        'durationMinutes': durationMinutes,
        'enabled': enabled,
        'smartEt': smartEt,
      };

  static ({int h, int m})? parseTime(String t) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(t.trim());
    if (m == null) return null;
    final h = int.parse(m.group(1)!), mi = int.parse(m.group(2)!);
    if (h > 23 || mi > 59) return null;
    return (h: h, m: mi);
  }

  /// الميعاد الجاي (أو null لو مقفول / مفيش أيام).
  DateTime? nextRun(DateTime now) {
    if (!enabled || days.isEmpty || times.isEmpty) return null;
    DateTime? best;
    for (var d = 0; d < 8; d++) {
      final day = DateTime(now.year, now.month, now.day + d);
      if (!days.contains(day.weekday)) continue;
      for (final t in times) {
        final p = parseTime(t);
        if (p == null) continue;
        final at = DateTime(day.year, day.month, day.day, p.h, p.m);
        if (!at.isAfter(now)) continue;
        if (best == null || at.isBefore(best)) best = at;
      }
      if (best != null) return best;
    }
    return best;
  }
}

/// شجرة لحساب احتياج المية.
class DemandTree {
  final double lat, lon, crownDiameterM;
  final String species;
  const DemandTree(this.lat, this.lon, this.species, this.crownDiameterM);
}

class ZoneDemand {
  final double needLiters; // احتياج النهارده
  final double gotLiters; // اللي اتروى النهارده
  final int trees;
  const ZoneDemand(this.needLiters, this.gotLiters, this.trees);

  double get deficitLiters => math.max(0, needLiters - gotLiters);

  /// 0 = خدت كفايتها، 1 = ماخدتش حاجة.
  double get deficitRatio =>
      needLiters <= 0
          ? 0
          : (deficitLiters / needLiters).clamp(0.0, 1.0).toDouble();
}

class WhatIf {
  final double liters;
  final double? before;
  final double? after;
  final double drainedLiters; // زيادة عن سعة التربة (بتتسرّب لتحت)
  final int basedOnIrrigations; // 0 = تقدير من حجم التربة
  const WhatIf(this.liters, this.before, this.after, this.drainedLiters,
      this.basedOnIrrigations);
}

class WaterOps extends ChangeNotifier {
  WaterOps._();
  static final WaterOps instance = WaterOps._();

  final List<Valve> valves = [];
  final List<Pipe> pipes = [];
  final List<IrrigationSchedule> schedules = [];

  WeatherSummary? weather;

  /// سبب آخر تأجيل لكل جدول (مثلاً "rain expected").
  final Map<String, String> lastSkip = {};

  String? _uid;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _vSub, _pSub, _sSub;
  Timer? _runner;
  final Set<String> _fired = {};

  IrrigationHub get _hub => IrrigationHub.instance;
  FirebaseFirestore get _db => FirebaseFirestore.instance;
  CollectionReference<Map<String, dynamic>> get _valveCol =>
      _db.collection('valves');
  CollectionReference<Map<String, dynamic>> get _pipeCol =>
      _db.collection('pipes');
  CollectionReference<Map<String, dynamic>> get _schedCol =>
      _db.collection('schedules');

  // ───────────────────────── ربط / فك ─────────────────────────

  Future<void> bind(String uid) async {
    await unbind();
    _uid = uid;
    List<T> parse<T>(QuerySnapshot<Map<String, dynamic>> s,
        T Function(String, Map<String, dynamic>) f) {
      final out = <T>[];
      for (final d in s.docs) {
        try {
          out.add(f(d.id, d.data()));
        } catch (e) {
          debugPrint('Skipping ${d.reference.path}: $e');
        }
      }
      return out;
    }

    void err(Object e) => debugPrint('WaterOps listen error: $e');
    _vSub = _valveCol.snapshots().listen((s) {
      valves
        ..clear()
        ..addAll(parse(s, Valve.fromJson)
          ..sort((a, b) => a.name.compareTo(b.name)));
      notifyListeners();
    }, onError: err);
    _pSub = _pipeCol.snapshots().listen((s) {
      pipes
        ..clear()
        ..addAll(parse(s, Pipe.fromJson));
      notifyListeners();
    }, onError: err);
    _sSub = _schedCol.snapshots().listen((s) {
      schedules
        ..clear()
        ..addAll(parse(s, IrrigationSchedule.fromJson));
      notifyListeners();
    }, onError: err);

    _runner = Timer.periodic(const Duration(seconds: 30), (_) => runSchedules());
    unawaited(refreshWeather());
  }

  Future<void> unbind() async {
    _runner?.cancel();
    _runner = null;
    await _vSub?.cancel();
    await _pSub?.cancel();
    await _sSub?.cancel();
    _vSub = _pSub = _sSub = null;
    _uid = null;
    valves.clear();
    pipes.clear();
    schedules.clear();
    lastSkip.clear();
    _fired.clear();
    notifyListeners();
  }

  Future<void> refreshWeather() async {
    final z = _hub.zones.isNotEmpty ? _hub.zones.first : null;
    weather = await WeatherService.instance
        .today(z?.latitude ?? 30.0205, z?.longitude ?? 30.98);
    notifyListeners();
  }

  // ───────────────────────── تعديل (Manager / Supervisor) ─────────────────────────

  Future<bool> _guard(String action, Future<void> Function() op) async {
    if (!AppData.instance.requireEdit(action)) return false;
    try {
      await op();
      return true;
    } on FirebaseException catch (e) {
      AppData.instance.showNotice(e.code == 'permission-denied'
          ? 'Your role is not allowed to $action.'
          : 'Could not $action: ${e.message ?? e.code}');
      return false;
    }
  }

  Future<bool> addValve(Valve v) =>
      _guard('add valves', () async {
        await _valveCol.add(v.toJson());
      });
  Future<bool> deleteValve(String id) => _guard('delete valves', () async {
        await _valveCol.doc(id).delete();
        for (final p in pipes.where((p) => p.valveId == id)) {
          await _pipeCol.doc(p.id).delete();
        }
      });

  Future<bool> addPipe(String valveId, List<CompoundPoint> points) =>
      _guard('draw pipes', () async {
        await _pipeCol.add({
          'valveId': valveId,
          'points': [
            for (final p in points) {'lat': p.lat, 'lon': p.lon}
          ],
        });
      });
  Future<bool> deletePipe(String id) =>
      _guard('delete pipes', () => _pipeCol.doc(id).delete());

  Future<bool> saveSchedule(IrrigationSchedule s) =>
      _guard('change the irrigation schedule', () async {
        if (s.id.isEmpty) {
          await _schedCol.add(s.toJson());
        } else {
          await _schedCol.doc(s.id).set(s.toJson());
        }
      });
  Future<bool> deleteSchedule(String id) => _guard(
      'change the irrigation schedule', () => _schedCol.doc(id).delete());

  CompoundModel? zoneOf(Valve v) {
    for (final z in _hub.zones) {
      if (z.id == v.zoneId) return z;
    }
    return null;
  }

  CompoundModel? zoneAt(double lat, double lon) {
    for (final z in _hub.zones) {
      if (z.contains(lat, lon)) return z;
    }
    return null;
  }

  double flowFor(Valve v) => v.flowLpm ?? _hub.flowLitersPerMinute;

  /// مفتوح = في أمر ري شغّال لمنطقته. "opening" = لسه pending.
  IrrigationEvent? activeFor(Valve v) => _hub.activeEventFor(v.zoneId);

  Future<void> openValve(Valve v, int minutes) async {
    final z = zoneOf(v);
    if (z == null) {
      AppData.instance.showNotice('${v.name} is not linked to a zone.');
      return;
    }
    await _hub.requestIrrigation(z, minutes, source: 'valve');
  }

  Future<void> closeValve(Valve v) async {
    final e = activeFor(v);
    if (e != null) await _hub.cancelEvent(e.id);
  }

  /// زرار الطوارئ: يلغي كل أوامر الري اللي لسه شغالة أو مستنية.
  Future<int> stopAll() async {
    if (!AppData.instance.requireEdit('stop irrigation')) return 0;
    final active = _hub.events.where((e) => e.isActive).toList();
    for (final e in active) {
      await _hub.cancelEvent(e.id);
    }
    return active.length;
  }

  // ───────────────────────── جدول الري ─────────────────────────

  /// بيشتغل كل 30 ثانية على جهاز الـ Manager (والسيرفر بيعمل نفس الشغل).
  /// رقم الأمر ثابت لكل ميعاد (sch_<id>_<yyyyMMddHHmm>)، فلو الاتنين شغالين
  /// الأمر مش بيتكرر.
  Future<void> runSchedules() async {
    if (_uid == null || !AppData.instance.isManager) return;
    final now = DateTime.now();
    for (final s in schedules) {
      if (!s.enabled || !s.days.contains(now.weekday)) continue;
      for (final t in s.times) {
        final p = IrrigationSchedule.parseTime(t);
        if (p == null) continue;
        final at = DateTime(now.year, now.month, now.day, p.h, p.m);
        final late = now.difference(at);
        if (late.isNegative || late > const Duration(minutes: 5)) continue;
        final id = 'sch_${s.id}_${_stamp(at)}';
        if (!_fired.add(id)) continue;
        await _fire(s, id);
      }
    }
  }

  static String _stamp(DateTime t) =>
      '${t.year}${_2(t.month)}${_2(t.day)}${_2(t.hour)}${_2(t.minute)}';
  static String _2(int v) => v.toString().padLeft(2, '0');

  Future<void> _fire(IrrigationSchedule s, String id) async {
    CompoundModel? zone;
    for (final z in _hub.zones) {
      if (z.id == s.zoneId) zone = z;
    }
    final zn = zone;
    if (zn == null) return;
    if (_hub.activeEventFor(zn.id) != null) {
      lastSkip[s.id] = 'already irrigating';
      notifyListeners();
      return;
    }
    var minutes = s.durationMinutes;
    if (s.smartEt) {
      await refreshWeather();
      final w = weather;
      if (w != null && w.rainExpected) {
        lastSkip[s.id] = 'rain expected';
        notifyListeners();
        return;
      }
      final m = _hub.zoneStatus(zn).moisture;
      if (m != null && m >= 45) {
        lastSkip[s.id] = 'soil already wet (${m.round()}%)';
        notifyListeners();
        return;
      }
      minutes = (minutes * etFactor)
          .round()
          .clamp(1, IrrigationHub.maxMinutes)
          .toInt();
    }
    final ref = _db.collection('irrigation_events').doc(id);
    try {
      await _db.runTransaction((tx) async {
        final snap = await tx.get(ref);
        if (snap.exists) return; // السيرفر أو جهاز تاني سبقنا
        tx.set(ref, {
          'zoneId': zn.id,
          'zoneName': zn.name,
          'durationMinutes': minutes,
          'status': 'pending',
          'requestedAt': FieldValue.serverTimestamp(),
          'requestedBy': _uid,
          'source': 'schedule',
          'simulated': false,
        });
      });
      lastSkip.remove(s.id);
    } catch (e) {
      debugPrint('Schedule ${s.id} failed: $e');
    }
    notifyListeners();
  }

  /// أقرب ميعاد ري لمنطقة.
  DateTime? nextRunFor(String zoneId) {
    final now = DateTime.now();
    DateTime? best;
    for (final s in schedules.where((s) => s.zoneId == zoneId)) {
      final n = s.nextRun(now);
      if (n != null && (best == null || n.isBefore(best))) best = n;
    }
    return best;
  }

  // ───────────────────────── احتياج المية (ET) ─────────────────────────

  /// ET0 النهارده بالمليمتر (من Open-Meteo، وإلا متوسط الشهر في القاهرة).
  double get et0Mm {
    final v = weather?.et0Mm;
    if (v != null && v > 0) return v;
    const monthly = [2.5, 3.2, 4.4, 5.8, 7.0, 7.8, 7.6, 7.0, 6.0, 4.6, 3.2, 2.5];
    return monthly[DateTime.now().month - 1];
  }

  bool get et0IsMeasured => (weather?.et0Mm ?? 0) > 0;

  /// المدة في الجدول بتتضرب في ده: يوم حر = أطول، يوم بارد = أقصر.
  double get etFactor => (et0Mm / 5.0).clamp(0.5, 1.6).toDouble();

  /// معامل المحصول (FAO-56، أشجار بالغة).
  static double kc(String species) {
    final s = species.toLowerCase();
    if (s.contains('palm') || s.contains('نخل')) return 0.9;
    if (s.contains('olive') || s.contains('زيتون')) return 0.65;
    if (s.contains('apple') || s.contains('تفاح')) return 0.85;
    if (s.contains('mango') || s.contains('مانج')) return 0.75;
    if (s.contains('fig') || s.contains('تين')) return 0.7;
    if (s.contains('orange') || s.contains('lemon') || s.contains('citrus')) {
      return 0.7;
    }
    return 0.7;
  }

  /// لتر في اليوم لشجرة: ET0 × Kc × مساحة التاج ÷ كفاءة التنقيط (0.9).
  /// (1 مم مية على 1 م² = 1 لتر)
  double treeLitersPerDay(String species, double crownDiameterM) {
    final area = math.pi * math.pow(crownDiameterM / 2, 2);
    return et0Mm * kc(species) * area / 0.9;
  }

  /// احتياج كل منطقة النهارده مقابل اللي اتروى.
  Map<String, ZoneDemand> demandByZone(Iterable<DemandTree> trees) {
    final need = <String, double>{};
    final count = <String, int>{};
    for (final t in trees) {
      for (final z in _hub.zones) {
        if (!z.contains(t.lat, t.lon)) continue;
        need[z.id] =
            (need[z.id] ?? 0) + treeLitersPerDay(t.species, t.crownDiameterM);
        count[z.id] = (count[z.id] ?? 0) + 1;
        break;
      }
    }
    final got = <String, double>{};
    for (final e in _hub.todayEvents) {
      got[e.zoneId] = (got[e.zoneId] ?? 0) + e.liters(_hub.flowLitersPerMinute);
    }
    return {
      for (final z in _hub.zones)
        z.id: ZoneDemand(need[z.id] ?? 0, got[z.id] ?? 0, count[z.id] ?? 0),
    };
  }

  /// مساحة تيجان الشجر جوه منطقة (للـ "لو رويت").
  double canopyM2(CompoundModel zone, Iterable<DemandTree> trees) {
    var a = 0.0;
    for (final t in trees) {
      if (zone.contains(t.lat, t.lon)) {
        a += math.pi * math.pow(t.crownDiameterM / 2, 2);
      }
    }
    return a;
  }

  // ───────────────────────── "لو رويت" ─────────────────────────

  static const double fieldCapacity = 45; // % رطوبة التربة لما تتشبّع

  WhatIf whatIf(CompoundModel zone, int minutes,
      {double? flowLpm, double canopyM2 = 0}) {
    final liters = minutes * (flowLpm ?? _hub.flowLitersPerMinute);
    final before = _hub.zoneStatus(zone).moisture;
    final learned = _learnedRate(zone);
    // مش متعلّم: التنقيط بيبلّ حوالي نص مساحة التاج لعمق 30 سم.
    final soilL = math.max(canopyM2, 50) * 0.5 * 300;
    final rate = learned?.rate ?? (100 / soilL);
    if (before == null) {
      return WhatIf(liters, null, null, 0, learned?.n ?? 0);
    }
    var after = before + liters * rate;
    var drained = 0.0;
    if (after > fieldCapacity) {
      drained = (after - fieldCapacity) / rate;
      after = fieldCapacity;
    }
    return WhatIf(liters, before, math.max(before, after),
        drained.clamp(0, liters).toDouble(), learned?.n ?? 0);
  }

  /// من آخر 3 ريّات خلصت: الرطوبة زادت كام % لكل لتر.
  ({double rate, int n})? _learnedRate(CompoundModel zone) {
    final nodeIds = {
      for (final n in _hub.nodes)
        if (zone.contains(n.lat, n.lon)) n.id
    };
    if (nodeIds.isEmpty) return null;
    final done = _hub.events
        .where((e) =>
            e.zoneId == zone.id &&
            e.status == IrrigationStatus.done &&
            e.startedAt != null &&
            e.finishedAt != null)
        .take(3);
    final rates = <double>[];
    for (final e in done) {
      double? avg(bool before) {
        final vals = <double>[];
        for (final id in nodeIds) {
          final rs = _hub.readings.where((r) =>
              r.nodeId == id &&
              r.soilMoisture != null &&
              (before
                  ? !r.at.isAfter(e.startedAt!) &&
                      e.startedAt!.difference(r.at) < const Duration(hours: 2)
                  : !r.at.isBefore(e.finishedAt!) &&
                      r.at.difference(e.finishedAt!) <
                          const Duration(hours: 3)));
          if (rs.isEmpty) continue;
          final pick = rs.reduce((a, b) => before
              ? (a.at.isAfter(b.at) ? a : b)
              : (a.at.isBefore(b.at) ? a : b));
          vals.add(pick.soilMoisture!);
        }
        return vals.isEmpty ? null : vals.reduce((a, b) => a + b) / vals.length;
      }

      final b = avg(true), a = avg(false);
      final l = e.liters(_hub.flowLitersPerMinute);
      if (b != null && a != null && a > b && l > 0) rates.add((a - b) / l);
    }
    if (rates.isEmpty) return null;
    return (rate: rates.reduce((a, b) => a + b) / rates.length, n: rates.length);
  }

  // ───────────────────────── إعادة تشغيل 24 ساعة ─────────────────────────

  /// رطوبة كل سينسور عند وقت معيّن (آخر قراية قبله بـ 3 ساعات بالكتير).
  Map<String, double> nodeMoistureAt(DateTime t) {
    final best = <String, DateTime>{};
    final out = <String, double>{};
    for (final r in _hub.readings) {
      final m = r.soilMoisture;
      if (m == null || r.at.isAfter(t)) continue;
      if (t.difference(r.at) > const Duration(hours: 3)) continue;
      final prev = best[r.nodeId];
      if (prev == null || r.at.isAfter(prev)) {
        best[r.nodeId] = r.at;
        out[r.nodeId] = m;
      }
    }
    return out;
  }

  /// نفس IDW بتاع الخريطة، بس بقيم وقت قديم.
  MoistureEstimate? estimateFrom(
      Map<String, double> values, double lat, double lon) {
    double sum = 0, den = 0, nearest = double.infinity;
    var n = 0;
    for (final s in _hub.nodes) {
      final v = values[s.id];
      if (v == null) continue;
      final d = CompoundModel.distanceMeters(lat, lon, s.lat, s.lon);
      if (d > IrrigationHub.maxEstimateMeters) continue;
      final dd = math.max(d, 5.0);
      final w = 1 / (dd * dd);
      sum += w * v;
      den += w;
      n++;
      nearest = math.min(nearest, d);
    }
    return n == 0 ? null : MoistureEstimate(sum / den, n, nearest);
  }

  /// أوامر الري اللي كانت شغالة في وقت معيّن.
  List<IrrigationEvent> eventsActiveAt(DateTime t) => [
        for (final e in _hub.events)
          if (e.startedAt != null &&
              !e.startedAt!.isAfter(t) &&
              (e.finishedAt ??
                      e.startedAt!.add(Duration(minutes: e.durationMinutes)))
                  .isAfter(t))
            e
      ];

  /// أوقات بداية الري في آخر 24 ساعة (علامات على الشريط).
  List<DateTime> irrigationMarks(DateTime from, DateTime to) => [
        for (final e in _hub.events)
          if (e.startedAt != null &&
              e.startedAt!.isAfter(from) &&
              e.startedAt!.isBefore(to))
            e.startedAt!
      ];

  // ───────────────────────── جرد الشجر (للداشبورد) ─────────────────────────

  List<DemandTree>? _jsonTrees;

  /// أشجار الـ JSON + أشجار الجرد، للداشبورد (الخريطة بتبعت بتاعتها).
  Future<List<DemandTree>> inventory(
      {required bool includeDemo,
      required double Function(String species) crownFor}) async {
    if (_jsonTrees == null) {
      try {
        final raw = await rootBundle.loadString('assets/data/tree_data.json');
        _jsonTrees = [
          for (final j in (jsonDecode(raw) as List).cast<Map<String, dynamic>>())
            DemandTree(
                (j['lat'] as num).toDouble(),
                (j['lon'] as num).toDouble(),
                (j['species'] ?? 'Tree').toString(),
                crownFor((j['species'] ?? 'Tree').toString())),
        ];
      } catch (_) {
        _jsonTrees = const [];
      }
    }
    return [
      if (includeDemo) ...?_jsonTrees,
      for (final t in AppData.instance.trees)
        DemandTree(t.latitude, t.longitude, t.species.label,
            t.crownDiameterM ?? crownFor(t.species.label)),
    ];
  }
}
