import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show Color;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/compound_model.dart';
import '../models/irrigation_event_model.dart';
import '../models/sensor_model.dart' show SensorStatus, SensorType, SensorTypeX;
import '../models/sensor_node_model.dart';
import '../models/sensor_reading_model.dart';
import '../services/weather_service.dart';

/// حدود الرطوبة (% تربة). تحت الأول = حرج، تحت التاني = محتاجة ري.
const double kSoilCritical = 20;
const double kSoilLow = 35;

/// لون الرطوبة للخريطة الحرارية: بني (جاف) ← أصفر ← أخضر ← أزرق (مبلول).
Color moistureColor(double m) {
  const dry = Color(0xFFB5651D);
  const low = Color(0xFFE2A93A);
  const ok = Color(0xFF2E9E4F);
  const wet = Color(0xFF1E6FD9);
  if (m <= 15) return dry;
  if (m < 35) return Color.lerp(dry, low, (m - 15) / 20)!;
  if (m < 60) return Color.lerp(low, ok, (m - 35) / 25)!;
  return Color.lerp(ok, wet, ((m - 60) / 30).clamp(0.0, 1.0).toDouble())!;
}

/// تقدير رطوبة نقطة من السينسورات اللي حواليها (IDW).
class MoistureEstimate {
  final double value;
  final int sources;
  final double nearestMeters;
  const MoistureEstimate(this.value, this.sources, this.nearestMeters);
}

/// رطوبة منطقة ري: مقاسة (سينسورات جواها) أو مقدّرة (من اللي حواليها).
class ZoneStatus {
  final double? moisture;
  final bool measured;
  final int sensors;
  final double? nearestMeters;
  const ZoneStatus({
    required this.moisture,
    required this.measured,
    required this.sensors,
    this.nearestMeters,
  });
}

enum AdviceKind { irrigate, skipRain, ok, noData }

class ZoneAdvice {
  final AdviceKind kind;
  final int? minutes;
  final String reason;
  final ZoneStatus status;
  final WeatherSummary? weather;
  const ZoneAdvice({
    required this.kind,
    required this.reason,
    required this.status,
    this.minutes,
    this.weather,
  });
}

/// ملخّص نوع قياس واحد (رطوبة تربة / حرارة / رطوبة هوا) على مستوى كل السينسورات.
class NodeMetricSummary {
  final SensorType type;
  final double? average;

  /// السينسورات اللي قراءتها حديثة وبتساهم في المتوسط.
  final List<SensorNode> nodes;
  final int totalNodes;
  final bool anySimulated;
  final DateTime? updatedAt;

  const NodeMetricSummary({
    required this.type,
    required this.average,
    required this.nodes,
    required this.totalNodes,
    required this.anySimulated,
    required this.updatedAt,
  });

  String get label => type.label;
  String get unit => type.unit;

  SensorStatus? get status {
    final a = average;
    return a == null ? null : IrrigationHub.statusFor(type, a);
  }
}

/// كل حاجات الري والـ GIS: السينسورات، ومناطق الري، وأوامر/سجل الري،
/// وتقدير الرطوبة، والتوصية، والمحاكي.
///
/// Firestore (مشتركة لكل الشركة):
///   sensor_nodes/{id}      ← الـ backend (الـ ESP32) بيكتب آخر قراءة هنا
///   sensor_readings/{id}   ← سجل القراءات (للرسم البياني)
///   zones/{id}             ← مناطق الري (مضلعات)
///   irrigation_events/{id} ← أوامر الري + السجل
///   settings/irrigation    ← تدفق الصمام والهدف اليومي
///
/// الصلاحيات بتتطبق في firestore.rules. هنا بنتأكد قبل الكتابة بس عشان
/// نعرض رسالة واضحة بدل ما الكتابة تترفض من غير ما المستخدم يفهم.
class IrrigationHub extends ChangeNotifier {
  IrrigationHub._();
  static final IrrigationHub instance = IrrigationHub._();

  // ─── الثوابت اللي بتحدد القرار (راجعها مع المشرف) ───
  /// أبعد مسافة بنقدّر منها رطوبة من سينسور.
  static const double maxEstimateMeters = 300;
  static const double moistureTarget = kSoilLow;
  static const int minMinutes = 10;
  static const int maxMinutes = 45;

  String? _uid;
  String? error;

  final List<SensorNode> nodes = [];
  final List<CompoundModel> zones = [];
  final List<IrrigationEvent> events = [];
  final List<SensorReading> readings = [];

  double flowLitersPerMinute = 20;
  double dailyTargetLiters = 2000;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _nodeSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _zoneSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _eventSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _readingSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _settingsSub;

  // ─── المحاكي ───
  Timer? _simTimer;
  bool simulatorOn = false;

  /// الصمام المحاكى: 1 دقيقة ري = 3 ثواني.
  bool simulateValve = true;
  final math.Random _rnd = math.Random();

  /// المحاكي بيسجّل قراءة في السجل كل 10 دقايق بس (عشان حدود Firestore المجانية).
  DateTime? _lastReadingLog;

  /// آخر مرة المحاكي كتب فيها (للعرض في الشاشة).
  DateTime? lastSimAt;
  int lastSimWrites = 0;

  bool get isBound => _uid != null;

  // ─── الصلاحيات (AppData بتظبطها بعد ما تعرف دور المستخدم) ───
  bool Function()? canEditFn;
  bool Function()? isManagerFn;
  void Function(String message)? onNotice;

  bool get _canEdit => canEditFn?.call() ?? false;
  bool get _isManager => isManagerFn?.call() ?? false;

  bool _requireEdit(String action) {
    if (_canEdit) return true;
    onNotice?.call('Only managers and supervisors can $action.');
    return false;
  }

  bool _requireManager(String action) {
    if (_isManager) return true;
    onNotice?.call('Only managers can $action.');
    return false;
  }

  /// لو الدور اتغير وهو فاتح التطبيق: المحاكي للـ manager بس.
  void onRoleChanged() {
    if (simulatorOn && !_isManager) setSimulator(false);
    notifyListeners();
  }

  // ─── الري التلقائي (Smart irrigation) ───
  /// AppData بتظبطها: true لما Smart irrigation شغّال وفي وضع Auto.
  bool Function()? autoEnabled;

  /// أقل مدة بين رييْن تلقائيين لنفس المنطقة.
  static const Duration autoCooldown = Duration(hours: 3);

  Timer? _autoTimer;
  Timer? _autoSoonTimer;
  bool _autoBusy = false;
  final Map<String, DateTime> _lastAutoRequest = {};
  int get simulatedNodeCount => nodes.where((n) => n.simulated).length;
  List<SensorNode> get freshNodes => nodes.where((n) => n.isFresh).toList();

  // ───────────────────────── Firestore paths ─────────────────────────
  FirebaseFirestore get _db => FirebaseFirestore.instance;
  CollectionReference<Map<String, dynamic>> get _nodeCol =>
      _db.collection('sensor_nodes');
  CollectionReference<Map<String, dynamic>> get _zoneCol =>
      _db.collection('zones');
  CollectionReference<Map<String, dynamic>> get _eventCol =>
      _db.collection('irrigation_events');
  CollectionReference<Map<String, dynamic>> get _readingCol =>
      _db.collection('sensor_readings');
  DocumentReference<Map<String, dynamic>> get _settingsDoc =>
      _db.collection('settings').doc('irrigation');

  // ───────────────────────── bind / unbind ─────────────────────────
  Future<void> bind(String uid) async {
    await unbind();
    _uid = uid;

    _nodeSub = _nodeCol.snapshots().listen((s) {
      final list = _parse(s.docs, SensorNode.fromJson)
        ..sort((a, b) => a.name.compareTo(b.name));
      nodes
        ..clear()
        ..addAll(list);
      notifyListeners();
      _autoSoon();
    }, onError: _onError);

    _zoneSub = _zoneCol.snapshots().listen((s) {
      final list = _parse(s.docs, CompoundModel.fromJson)
        ..sort((a, b) => a.name.compareTo(b.name));
      zones
        ..clear()
        ..addAll(list);
      notifyListeners();
    }, onError: _onError);

    _eventSub = _eventCol
        .orderBy('requestedAt', descending: true)
        .limit(100)
        .snapshots()
        .listen((s) {
      events
        ..clear()
        ..addAll(_parse(s.docs, IrrigationEvent.fromJson));
      notifyListeners();
    }, onError: _onError);

    // آخر 800 قراءة (حوالي 12 ساعة لـ 6 سينسورات بتسجّل كل 10 دقايق)
    _readingSub = _readingCol
        .orderBy('at', descending: true)
        .limit(800)
        .snapshots()
        .listen((s) {
      readings
        ..clear()
        ..addAll(_parse(s.docs, SensorReading.fromJson));
      notifyListeners();
    }, onError: _onError);

    _settingsSub = _settingsDoc.snapshots().listen((s) {
      final d = s.data();
      if (d == null) return;
      flowLitersPerMinute =
          (d['flowLitersPerMinute'] as num?)?.toDouble() ?? flowLitersPerMinute;
      dailyTargetLiters =
          (d['dailyTargetLiters'] as num?)?.toDouble() ?? dailyTargetLiters;
      notifyListeners();
    }, onError: _onError);

    _autoTimer =
        Timer.periodic(const Duration(seconds: 60), (_) => evaluateAuto());
  }

  Future<void> unbind() async {
    _simTimer?.cancel();
    _simTimer = null;
    simulatorOn = false;
    _autoTimer?.cancel();
    _autoTimer = null;
    _autoSoonTimer?.cancel();
    _autoSoonTimer = null;
    _lastAutoRequest.clear();
    await _nodeSub?.cancel();
    await _zoneSub?.cancel();
    await _eventSub?.cancel();
    await _readingSub?.cancel();
    await _settingsSub?.cancel();
    _nodeSub = _zoneSub = _eventSub = _readingSub = _settingsSub = null;
    _lastReadingLog = null;
    _uid = null;
    error = null;
    nodes.clear();
    zones.clear();
    events.clear();
    readings.clear();
    flowLitersPerMinute = 20;
    dailyTargetLiters = 2000;
    notifyListeners();
  }

  List<T> _parse<T>(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
      T Function(String, Map<String, dynamic>) build) {
    final out = <T>[];
    for (final d in docs) {
      try {
        out.add(build(d.id, d.data()));
      } catch (e) {
        debugPrint('Skipping malformed ${d.reference.path}: $e');
      }
    }
    return out;
  }

  void _onError(Object e) {
    error = 'Firestore error: $e';
    debugPrint(error);
    notifyListeners();
  }

  Future<void> _write(Future<void> Function() op) async {
    try {
      await op();
    } catch (e) {
      error = 'Write failed: $e';
      debugPrint(error);
      if (e is FirebaseException && e.code == 'permission-denied') {
        onNotice?.call('Your role is not allowed to do this.');
      }
      notifyListeners();
    }
  }

  // ───────────────────────── Sensors ─────────────────────────
  void addNode(SensorNode n) {
    if (!_requireEdit('add sensors')) return;
    nodes.add(n);
    notifyListeners();
    _write(() => _nodeCol.doc(n.id).set(n.toJson()));
  }

  void deleteNode(String id) {
    if (!_requireEdit('delete sensors')) return;
    nodes.removeWhere((n) => n.id == id);
    notifyListeners();
    _write(() => _nodeCol.doc(id).delete());
  }

  /// 6 سينسورات تجريبية موزعة جوه المنطقة (محاكاة). كل واحد معلّم simulated.
  Future<int> createDemoSensors(CompoundModel area, {int count = 6}) async {
    if (!_requireManager('create demo sensors')) return 0;
    final pts = _pointsInside(area, count);
    if (pts.isEmpty || _uid == null) return 0;
    final batch = FirebaseFirestore.instance.batch();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    for (var i = 0; i < pts.length; i++) {
      final id = 'demo_${stamp}_$i';
      final name = 'Sensor ${String.fromCharCode(65 + i)}';
      final moisture = (18 + _rnd.nextInt(55)).toDouble();
      final temp = double.parse((25 + _rnd.nextDouble() * 6).toStringAsFixed(1));
      final hum = double.parse((45 + _rnd.nextDouble() * 20).toStringAsFixed(1));
      // نضيفه في الذاكرة فوراً (الـ UI والمحاكي يشوفوه علطول)، والـ snapshot هيأكّد
      nodes.add(SensorNode(
        id: id,
        name: name,
        lat: pts[i].lat,
        lon: pts[i].lon,
        soilMoisture: moisture,
        temperature: temp,
        humidity: hum,
        updatedAt: DateTime.now(),
        simulated: true,
      ));
      batch.set(_nodeCol.doc(id), {
        'name': name,
        'lat': pts[i].lat,
        'lon': pts[i].lon,
        'simulated': true,
        'soilMoisture': moisture,
        'temperature': temp,
        'humidity': hum,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      batch.set(_readingCol.doc(),
          _readingDoc(id, moisture, temp, hum, DateTime.now(), simulated: true));
    }
    notifyListeners();
    try {
      await batch.commit();
    } catch (e) {
      error = 'Write failed: $e';
      notifyListeners();
      return 0;
    }
    return pts.length;
  }

  List<CompoundPoint> _pointsInside(CompoundModel area, int count) {
    final ring = _ringOf(area);
    double minLat = ring.first.lat, maxLat = minLat;
    double minLon = ring.first.lon, maxLon = minLon;
    for (final p in ring) {
      minLat = math.min(minLat, p.lat);
      maxLat = math.max(maxLat, p.lat);
      minLon = math.min(minLon, p.lon);
      maxLon = math.max(maxLon, p.lon);
    }
    const n = 14;
    final inside = <CompoundPoint>[];
    for (var r = 0; r < n; r++) {
      for (var c = 0; c < n; c++) {
        final lat = minLat + (r + 0.5) * (maxLat - minLat) / n;
        final lon = minLon + (c + 0.5) * (maxLon - minLon) / n;
        if (area.contains(lat, lon)) inside.add(CompoundPoint(lat, lon));
      }
    }
    if (inside.length <= count) return inside;
    final step = inside.length / count;
    return [for (var i = 0; i < count; i++) inside[(i * step + step / 2).floor()]];
  }

  // ───────────────────────── Zones ─────────────────────────
  void addZone(CompoundModel z) {
    if (!_requireEdit('add irrigation zones')) return;
    zones.add(z);
    notifyListeners();
    _write(() => _zoneCol.doc(z.id).set(z.toJson()));
  }

  Future<void> addZones(List<CompoundModel> list) async {
    if (!_requireEdit('add irrigation zones')) return;
    zones.addAll(list);
    notifyListeners();
    final batch = FirebaseFirestore.instance.batch();
    for (final z in list) {
      batch.set(_zoneCol.doc(z.id), z.toJson());
    }
    await _write(() => batch.commit());
  }

  void deleteZone(String id) {
    if (!_requireEdit('delete irrigation zones')) return;
    zones.removeWhere((z) => z.id == id);
    notifyListeners();
    _write(() => _zoneCol.doc(id).delete());
  }

  /// بيقسّم منطقة (كمبوند) لشبكة rows × cols ويقص كل خلية على حدود المنطقة.
  List<CompoundModel> splitIntoZones(CompoundModel area, int rows, int cols) {
    final ring = _ringOf(area);
    double minLat = ring.first.lat, maxLat = minLat;
    double minLon = ring.first.lon, maxLon = minLon;
    for (final p in ring) {
      minLat = math.min(minLat, p.lat);
      maxLat = math.max(maxLat, p.lat);
      minLon = math.min(minLon, p.lon);
      maxLon = math.max(maxLon, p.lon);
    }
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final out = <CompoundModel>[];
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final la0 = minLat + r * (maxLat - minLat) / rows;
        final la1 = minLat + (r + 1) * (maxLat - minLat) / rows;
        final lo0 = minLon + c * (maxLon - minLon) / cols;
        final lo1 = minLon + (c + 1) * (maxLon - minLon) / cols;
        var poly = ring;
        poly = _clipHalf(poly, (p) => p.lat >= la0, (a, b) => _atLat(a, b, la0));
        poly = _clipHalf(poly, (p) => p.lat <= la1, (a, b) => _atLat(a, b, la1));
        poly = _clipHalf(poly, (p) => p.lon >= lo0, (a, b) => _atLon(a, b, lo0));
        poly = _clipHalf(poly, (p) => p.lon <= lo1, (a, b) => _atLon(a, b, lo1));
        if (poly.length < 3 || CompoundModel.polygonAreaM2(poly) < 50) continue;
        out.add(CompoundModel.polygonal(
          id: 'zone_${stamp}_${r}_$c',
          name: 'Zone ${out.length + 1}',
          points: poly,
        ));
      }
    }
    return out;
  }

  List<CompoundPoint> _ringOf(CompoundModel a) {
    if (a.isPolygon) return List.of(a.polygon);
    const n = 24;
    return [
      for (var i = 0; i < n; i++)
        CompoundPoint(
          a.latitude + a.radiusMeters * math.sin(i * 2 * math.pi / n) / 110574,
          a.longitude +
              a.radiusMeters *
                  math.cos(i * 2 * math.pi / n) /
                  (111320 * math.cos(a.latitude * math.pi / 180)),
        ),
    ];
  }

  List<CompoundPoint> _clipHalf(
      List<CompoundPoint> input,
      bool Function(CompoundPoint) inside,
      CompoundPoint Function(CompoundPoint, CompoundPoint) cross,
      ) {
    final out = <CompoundPoint>[];
    for (var i = 0; i < input.length; i++) {
      final cur = input[i];
      final prev = input[(i + input.length - 1) % input.length];
      final curIn = inside(cur);
      final prevIn = inside(prev);
      if (curIn) {
        if (!prevIn) out.add(cross(prev, cur));
        out.add(cur);
      } else if (prevIn) {
        out.add(cross(prev, cur));
      }
    }
    return out;
  }

  CompoundPoint _atLat(CompoundPoint a, CompoundPoint b, double lat) {
    final t = (lat - a.lat) / (b.lat - a.lat);
    return CompoundPoint(lat, a.lon + t * (b.lon - a.lon));
  }

  CompoundPoint _atLon(CompoundPoint a, CompoundPoint b, double lon) {
    final t = (lon - a.lon) / (b.lon - a.lon);
    return CompoundPoint(a.lat + t * (b.lat - a.lat), lon);
  }

  // ───────────────────────── GIS: تقدير الرطوبة ─────────────────────────
  /// IDW: كل سينسور حديث جوه [maxEstimateMeters] بيشارك بوزن 1/المسافة².
  /// بيرجع null لو مفيش سينسور قريب (مبنخمّنش من بعيد).
  MoistureEstimate? estimateAt(double lat, double lon) {
    double sum = 0, den = 0, nearest = double.infinity;
    int n = 0;
    for (final s in nodes) {
      if (!s.isFresh) continue;
      final d = CompoundModel.distanceMeters(lat, lon, s.lat, s.lon);
      if (d > maxEstimateMeters) continue;
      final dd = math.max(d, 5.0);
      final w = 1 / (dd * dd);
      sum += w * s.soilMoisture!;
      den += w;
      n++;
      nearest = math.min(nearest, d);
    }
    if (n == 0) return null;
    return MoistureEstimate(sum / den, n, nearest);
  }

  ZoneStatus zoneStatus(CompoundModel z) {
    final inside =
    nodes.where((n) => n.isFresh && z.contains(n.lat, n.lon)).toList();
    if (inside.isNotEmpty) {
      final avg =
          inside.fold<double>(0, (s, n) => s + n.soilMoisture!) / inside.length;
      return ZoneStatus(moisture: avg, measured: true, sensors: inside.length);
    }
    final est = estimateAt(z.latitude, z.longitude);
    if (est != null) {
      return ZoneStatus(
        moisture: est.value,
        measured: false,
        sensors: est.sources,
        nearestMeters: est.nearestMeters,
      );
    }
    return const ZoneStatus(moisture: null, measured: false, sensors: 0);
  }

  // ───────────────────────── توصية الري ─────────────────────────
  /// قاعدة بسيطة (مش حساب زراعي، راجعها مع المشرف):
  ///  - الرطوبة ≥ الهدف: مفيش ري.
  ///  - غير كده: المدة = 10 دقايق + 1 دقيقة لكل 1% تحت الهدف (من 10 لـ 45).
  ///  - لو مطر متوقع النهارده: تأجيل، إلا لو الرطوبة حرجة.
  Future<ZoneAdvice> adviceFor(CompoundModel z) async {
    final status = zoneStatus(z);
    final m = status.moisture;
    if (m == null) {
      return ZoneAdvice(
        kind: AdviceKind.noData,
        status: status,
        reason: 'No fresh sensor readings near this zone.',
      );
    }
    final weather = await WeatherService.instance.today(z.latitude, z.longitude);
    final mText = m.round();

    if (m >= moistureTarget) {
      return ZoneAdvice(
        kind: AdviceKind.ok,
        status: status,
        weather: weather,
        reason: 'Moisture is $mText% (target ${moistureTarget.round()}% or more). '
            'No irrigation needed.',
      );
    }
    final minutes = (minMinutes + (moistureTarget - m))
        .clamp(minMinutes.toDouble(), maxMinutes.toDouble())
        .round();

    if (weather != null && weather.rainExpected && m >= kSoilCritical) {
      return ZoneAdvice(
        kind: AdviceKind.skipRain,
        status: status,
        weather: weather,
        reason: 'Moisture is low ($mText%) but rain is expected today '
            '(${weather.precipitationMm.toStringAsFixed(1)} mm, '
            '${weather.precipitationProbability}%). Suggest waiting.',
      );
    }
    return ZoneAdvice(
      kind: AdviceKind.irrigate,
      minutes: minutes,
      status: status,
      weather: weather,
      reason: 'Moisture is $mText%, below ${moistureTarget.round()}%. '
          'Suggested $minutes min.'
          '${weather != null && weather.rainExpected ? ' Rain is expected, but moisture is critical.' : ''}',
    );
  }

  // ───────────────────────── أوامر الري + السجل ─────────────────────────
  Future<void> requestIrrigation(CompoundModel zone, int minutes,
      {String source = 'manual'}) async {
    if (!_requireEdit('start irrigation')) return;
    final id = DateTime.now().millisecondsSinceEpoch.toString();
    await _write(() => _eventCol.doc(id).set({
      'zoneId': zone.id,
      'zoneName': zone.name,
      'durationMinutes': minutes,
      'status': 'pending',
      'requestedAt': FieldValue.serverTimestamp(),
      'requestedBy': _uid,
      'source': source,
      'simulated': false,
    }));
    if (simulatorOn && simulateValve) _simulateTick();
  }

  Future<void> cancelEvent(String id) async {
    if (!_requireEdit('cancel irrigation')) return;
    await _write(() => _eventCol.doc(id).update({
      'status': 'cancelled',
      'finishedAt': FieldValue.serverTimestamp(),
      'cancelledBy': _uid,
    }));
  }

  IrrigationEvent? activeEventFor(String zoneId) {
    for (final e in events) {
      if (e.zoneId == zoneId && e.isActive) return e;
    }
    return null;
  }

  List<IrrigationEvent> get todayEvents {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day);
    return events
        .where((e) => e.requestedAt.isAfter(start) && e.countsForWater)
        .toList();
  }

  double get litersToday => todayEvents.fold<double>(
      0, (s, e) => s + e.liters(flowLitersPerMinute));

  bool get todayIncludesSimulated => todayEvents.any((e) => e.simulated);

  double get percentToday => dailyTargetLiters <= 0
      ? 0
      : math.min(100.0, litersToday / dailyTargetLiters * 100);

  void saveWaterSettings({required double flow, required double target}) {
    if (!_requireEdit('change water settings')) return;
    flowLitersPerMinute = flow;
    dailyTargetLiters = target;
    notifyListeners();
    _write(() => _settingsDoc.set({
      'flowLitersPerMinute': flow,
      'dailyTargetLiters': target,
    }, SetOptions(merge: true)));
  }

  // ───────────────────────── قراءات السينسورات (ملخّصات + تاريخ) ─────────────────────────
  /// أنواع القياس اللي السينسورات بتدعمها (مفيش مستوى مية).
  static const List<SensorType> measuredTypes = [
    SensorType.soilMoisture,
    SensorType.temperature,
    SensorType.humidity,
  ];

  /// نفس حدود الحالة اللي في باقي التطبيق.
  static SensorStatus statusFor(SensorType type, double v) {
    switch (type) {
      case SensorType.soilMoisture:
        return v < kSoilLow ? SensorStatus.low : SensorStatus.normal;
      case SensorType.temperature:
        return v > 30 ? SensorStatus.high : SensorStatus.normal;
      case SensorType.humidity:
        return v < 35 ? SensorStatus.low : SensorStatus.normal;
      case SensorType.waterLevel:
        return v < 30 ? SensorStatus.low : SensorStatus.normal;
    }
  }

  static double? valueOf(SensorNode n, SensorType type) {
    switch (type) {
      case SensorType.soilMoisture:
        return n.soilMoisture;
      case SensorType.temperature:
        return n.temperature;
      case SensorType.humidity:
        return n.humidity;
      case SensorType.waterLevel:
        return null;
    }
  }

  static double? _readingValue(SensorReading r, SensorType type) {
    switch (type) {
      case SensorType.soilMoisture:
        return r.soilMoisture;
      case SensorType.temperature:
        return r.temperature;
      case SensorType.humidity:
        return r.humidity;
      case SensorType.waterLevel:
        return null;
    }
  }

  /// متوسط نوع قياس على السينسورات اللي قراءتها حديثة.
  NodeMetricSummary metricSummary(SensorType type) {
    final fresh =
    nodes.where((n) => n.isFresh && valueOf(n, type) != null).toList();
    double? avg;
    if (fresh.isNotEmpty) {
      avg = fresh.fold<double>(0, (s, n) => s + valueOf(n, type)!) /
          fresh.length;
    }
    DateTime? latest;
    for (final n in fresh) {
      final t = n.updatedAt;
      if (t != null && (latest == null || t.isAfter(latest))) latest = t;
    }
    return NodeMetricSummary(
      type: type,
      average: avg,
      nodes: fresh,
      totalNodes: nodes.length,
      anySimulated: fresh.any((n) => n.simulated),
      updatedAt: latest,
    );
  }

  List<NodeMetricSummary> get metricSummaries =>
      [for (final t in measuredTypes) metricSummary(t)];

  /// آخر مرة أي سينسور بعت قراءة.
  DateTime? get lastReadingAt {
    DateTime? last;
    for (final n in nodes) {
      final t = n.updatedAt;
      if (t != null && (last == null || t.isAfter(last))) last = t;
    }
    return last;
  }

  /// متوسط كل ساعة لآخر [hours] ساعة (الساعات اللي فيها بيانات بس)،
  /// من الأقدم للأحدث. لو [nodeId] اتحدد بياخد سينسور واحد بس.
  List<double> hourlyHistory(SensorType type, {String? nodeId, int hours = 12}) {
    final now = DateTime.now();
    final ids = nodes.map((n) => n.id).toSet();
    final sums = <int, double>{};
    final counts = <int, int>{};
    for (final r in readings) {
      if (nodeId != null ? r.nodeId != nodeId : !ids.contains(r.nodeId)) {
        continue;
      }
      final v = _readingValue(r, type);
      if (v == null) continue;
      final bucket = math.max(0, now.difference(r.at).inMinutes) ~/ 60;
      if (bucket >= hours) continue;
      sums[bucket] = (sums[bucket] ?? 0) + v;
      counts[bucket] = (counts[bucket] ?? 0) + 1;
    }
    final keys = sums.keys.toList()..sort((a, b) => b.compareTo(a));
    return [for (final k in keys) sums[k]! / counts[k]!];
  }

  Map<String, dynamic> _readingDoc(
      String nodeId,
      double? soil,
      double? temp,
      double? hum,
      DateTime at, {
        bool simulated = false,
      }) =>
      {
        'nodeId': nodeId,
        'soilMoisture': soil,
        'temperature': temp,
        'humidity': hum,
        'at': Timestamp.fromDate(at),
        'simulated': simulated,
      };

  /// تاريخ تجريبي (12 ساعة) للسينسورات المحاكاة، عشان تشوف الرسم البياني ممتلي.
  Future<int> generateDemoHistory({int hours = 12}) async {
    if (!_requireManager('generate demo history')) return 0;
    final sims = nodes.where((n) => n.simulated).toList();
    if (sims.isEmpty || _uid == null) return 0;
    final batch = FirebaseFirestore.instance.batch();
    final now = DateTime.now();
    var count = 0;
    for (final n in sims) {
      double m = n.soilMoisture ?? 45;
      double t = n.temperature ?? 27;
      double h = n.humidity ?? 55;
      for (var i = 1; i <= hours; i++) {
        // بنرجع لورا: التربة كانت أبل شوية (بتنشف مع الوقت)
        m = (m + (_rnd.nextDouble() - 0.35) * 4).clamp(8.0, 92.0).toDouble();
        t = (t + (_rnd.nextDouble() - 0.5) * 1.2).clamp(18.0, 42.0).toDouble();
        h = (h + (_rnd.nextDouble() - 0.5) * 3).clamp(20.0, 90.0).toDouble();
        batch.set(
          _readingCol.doc(),
          _readingDoc(
            n.id,
            double.parse(m.toStringAsFixed(1)),
            double.parse(t.toStringAsFixed(1)),
            double.parse(h.toStringAsFixed(1)),
            now.subtract(Duration(hours: i, minutes: _rnd.nextInt(40))),
            simulated: true,
          ),
        );
        count++;
      }
    }
    try {
      await batch.commit();
    } catch (e) {
      error = 'Write failed: $e';
      notifyListeners();
      return 0;
    }
    return count;
  }

  /// بيمسح كل السينسورات المحاكاة وقراءاتها.
  Future<void> deleteSimulatedNodes() async {
    if (!_requireManager('delete demo sensors')) return;
    final refs = <DocumentReference<Map<String, dynamic>>>[
      for (final n in nodes.where((n) => n.simulated)) _nodeCol.doc(n.id),
      for (final r in readings.where((r) => r.simulated)) _readingCol.doc(r.id),
    ];
    nodes.removeWhere((n) => n.simulated);
    readings.removeWhere((r) => r.simulated);
    notifyListeners();
    for (var i = 0; i < refs.length; i += 400) {
      final batch = FirebaseFirestore.instance.batch();
      for (final ref in refs.skip(i).take(400)) {
        batch.delete(ref);
      }
      await _write(() => batch.commit());
    }
  }

  // ───────────────────────── الري التلقائي ─────────────────────────
  void _autoSoon() {
    _autoSoonTimer?.cancel();
    _autoSoonTimer = Timer(const Duration(seconds: 3), evaluateAuto);
  }

  /// لو Smart irrigation شغّال (Auto): بيدوّر على منطقة جافة وبيبعت أمر ري.
  /// الأمان:
  ///  - بس لو الرطوبة **مقاسة** (سينسور جوه المنطقة)، مش مقدّرة.
  ///  - منطقة واحدة في المرة، ومرة كل [autoCooldown] لكل منطقة.
  ///  - بيشتغل والتطبيق مفتوح (للتشغيل 24 ساعة لازم يتنقل لسيرفر).
  ///  - من جهاز الـ manager بس، عشان لو كذا حد فاتح التطبيق مايطلعوش أوامر مكررة.
  Future<void> evaluateAuto() async {
    if (_uid == null || _autoBusy || !_isManager) return;
    if (!(autoEnabled?.call() ?? false)) return;
    if (events.any((e) => e.isActive)) return;
    _autoBusy = true;
    try {
      final now = DateTime.now();
      for (final z in List.of(zones)) {
        final lastLocal = _lastAutoRequest[z.id];
        if (lastLocal != null && now.difference(lastLocal) < autoCooldown) {
          continue;
        }
        DateTime? lastEvent;
        for (final e in events) {
          if (e.zoneId != z.id || e.status == IrrigationStatus.cancelled) {
            continue;
          }
          if (lastEvent == null || e.requestedAt.isAfter(lastEvent)) {
            lastEvent = e.requestedAt;
          }
        }
        if (lastEvent != null && now.difference(lastEvent) < autoCooldown) {
          continue;
        }
        final advice = await adviceFor(z);
        if (advice.kind == AdviceKind.irrigate &&
            advice.status.measured &&
            advice.minutes != null) {
          _lastAutoRequest[z.id] = DateTime.now();
          await requestIrrigation(z, advice.minutes!, source: 'auto');
          break;
        }
      }
    } finally {
      _autoBusy = false;
    }
  }

  // ───────────────────────── المحاكي ─────────────────────────
  /// بيكتب قراءات تجريبية للسينسورات المعلّمة simulated كل 20 ثانية.
  /// (20 ثانية × 6 سينسورات ≈ 1000 كتابة في الساعة. شغّله وقت العرض بس.)
  void setSimulator(bool on) {
    if (on && !_requireManager('run the simulator')) return;
    simulatorOn = on;
    _simTimer?.cancel();
    _simTimer = null;
    if (on) {
      _simTimer =
          Timer.periodic(const Duration(seconds: 20), (_) => _simulateTick());
      _simulateTick();
    }
    notifyListeners();
  }

  void setSimulateValve(bool v) {
    simulateValve = v;
    notifyListeners();
  }

  Future<void> _simulateTick() async {
    if (_uid == null || !_isManager) return;
    final batch = FirebaseFirestore.instance.batch();
    var writes = 0;
    final tickNow = DateTime.now();
    final logReadings = _lastReadingLog == null ||
        tickNow.difference(_lastReadingLog!) >= const Duration(minutes: 10);

    for (final n in nodes.where((n) => n.simulated)) {
      final watering = events.any((e) =>
      e.status == IrrigationStatus.running &&
          zones.any((z) => z.id == e.zoneId && z.contains(n.lat, n.lon)));
      double m = n.soilMoisture ?? (40 + _rnd.nextInt(30)).toDouble();
      m += watering
          ? 8 + _rnd.nextDouble() * 4
          : -(0.3 + _rnd.nextDouble() * 0.7);
      m = m.clamp(5.0, 95.0).toDouble();
      final t = ((n.temperature ?? 28) + (_rnd.nextDouble() - 0.5))
          .clamp(18.0, 42.0)
          .toDouble();
      final h = ((n.humidity ?? 55) + (_rnd.nextDouble() - 0.5) * 2)
          .clamp(20.0, 90.0)
          .toDouble();
      batch.set(
        _nodeCol.doc(n.id),
        {
          'soilMoisture': double.parse(m.toStringAsFixed(1)),
          'temperature': double.parse(t.toStringAsFixed(1)),
          'humidity': double.parse(h.toStringAsFixed(1)),
          'updatedAt': FieldValue.serverTimestamp(),
          'simulated': true,
        },
        SetOptions(merge: true),
      );
      writes++;
      if (logReadings) {
        batch.set(
          _readingCol.doc(),
          _readingDoc(n.id, double.parse(m.toStringAsFixed(1)),
              double.parse(t.toStringAsFixed(1)),
              double.parse(h.toStringAsFixed(1)), tickNow,
              simulated: true),
        );
        writes++;
      }
    }
    if (logReadings) _lastReadingLog = tickNow;

    if (simulateValve) {
      final now = DateTime.now();
      for (final e in events) {
        if (e.status == IrrigationStatus.pending) {
          batch.update(_eventCol.doc(e.id), {
            'status': 'running',
            'startedAt': FieldValue.serverTimestamp(),
            'simulated': true,
          });
          writes++;
        } else if (e.status == IrrigationStatus.running &&
            e.simulated &&
            e.startedAt != null &&
            now.difference(e.startedAt!).inSeconds >= e.durationMinutes * 3) {
          batch.update(_eventCol.doc(e.id), {
            'status': 'done',
            'finishedAt': FieldValue.serverTimestamp(),
            'litersUsed': e.durationMinutes * flowLitersPerMinute,
          });
          writes++;
        }
      }
    }

    lastSimAt = DateTime.now();
    lastSimWrites = writes;
    if (writes == 0) {
      notifyListeners();
      return;
    }
    try {
      await batch.commit();
      error = null;
    } catch (e) {
      error = 'Simulator write failed: $e';
    }
    notifyListeners();
  }
}