import 'dart:async';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../data/mock_data.dart';
import '../../models/compound_model.dart';
import '../../models/tree_model.dart';

/// ============================================================
/// أدوات الخريطة: حجم التاج، ألوان الأنواع، قراية CSV، وإعدادات
/// طبقة الصور عالية الدقة (مشتركة للشركة في settings/map).
/// ============================================================

// ───────────────────────── التاج ─────────────────────────

/// متوسط قطر التاج بالمتر لكل نوع (شجر مثمر بالغ في مصر).
/// لو الشجرة ليها crownDiameterM متقاس، بنستخدمه بدل ده.
double crownDiameterFor(String species) {
  final s = species.toLowerCase();
  if (s.contains('palm') || s.contains('نخل')) return 6;
  if (s.contains('olive') || s.contains('زيتون')) return 5;
  if (s.contains('fig') || s.contains('تين')) return 5;
  if (s.contains('mango') || s.contains('مانج')) return 7;
  if (s.contains('orange') || s.contains('برتقال')) return 4;
  if (s.contains('lemon') || s.contains('ليمون')) return 3.5;
  if (s.contains('apple') || s.contains('تفاح')) return 4;
  if (s.contains('ficus') || s.contains('فيكس')) return 6;
  return 4.5;
}

/// متر لكل بكسل عند خط عرض وزوم معيّنين (Web Mercator).
double metersPerPixel(double lat, double zoom) =>
    156543.03392 * math.cos(lat * math.pi / 180) / math.pow(2, zoom);

// ───────────────────────── ألوان الأنواع ─────────────────────────

const List<Color> _speciesPalette = [
  Color(0xFFF59E0B), // برتقالي
  Color(0xFF84CC16), // ليموني
  Color(0xFF10B981),
  Color(0xFF06B6D4),
  Color(0xFF8B5CF6),
  Color(0xFFEC4899),
  Color(0xFFEF4444),
  Color(0xFFA16207),
];

/// لون ثابت لكل نوع (نفس النوع = نفس اللون في كل مرة).
Color speciesColor(String species) {
  final s = species.trim().toLowerCase();
  if (s.contains('orange')) return _speciesPalette[0];
  if (s.contains('lemon')) return _speciesPalette[1];
  if (s.contains('olive')) return const Color(0xFF65A30D);
  if (s.contains('palm')) return const Color(0xFFA16207);
  var h = 0;
  for (final c in s.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff;
  }
  return _speciesPalette[2 + h % (_speciesPalette.length - 2)];
}

// ───────────────────────── المسطرة ─────────────────────────

double pathLengthMeters(List<CompoundPoint> pts) {
  var total = 0.0;
  for (var i = 1; i < pts.length; i++) {
    total += CompoundModel.distanceMeters(
        pts[i - 1].lat, pts[i - 1].lon, pts[i].lat, pts[i].lon);
  }
  return total;
}

String formatMeters(double m) =>
    m >= 1000 ? '${(m / 1000).toStringAsFixed(2)} km' : '${m.round()} m';

String formatArea(double m2) {
  if (m2 >= 1e6) return '${(m2 / 1e6).toStringAsFixed(2)} km²';
  if (m2 >= 4200) {
    // الفدان = 4200 م² تقريباً
    return '${(m2 / 4200).toStringAsFixed(1)} feddan · ${m2.round()} m²';
  }
  return '${m2.round()} m²';
}

// ───────────────────────── استيراد CSV ─────────────────────────

class CsvImportResult {
  final List<TreeModel> trees;
  final List<String> errors;
  final int skipped;
  const CsvImportResult(this.trees, this.errors, this.skipped);
}

/// بيقرا CSV بنفس شكل assets/data/verified_tree_inventory_template.csv:
/// id,latitude,longitude,species,health_status,soil_moisture,last_observed_at,source
/// السطور اللي بتبدأ بـ # بتتجاهل. الأعمدة الناقصة مش مشكلة غير id/lat/lon.
CsvImportResult parseTreeCsv(String text, {String zone = ''}) {
  final lines = text
      .split(RegExp(r'\r?\n'))
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty && !l.startsWith('#'))
      .toList();
  if (lines.isEmpty) {
    return const CsvImportResult([], ['The file is empty.'], 0);
  }
  final header =
      _splitCsv(lines.first).map((h) => h.trim().toLowerCase()).toList();
  int col(List<String> names) {
    for (final n in names) {
      final i = header.indexOf(n);
      if (i >= 0) return i;
    }
    return -1;
  }

  final iId = col(['id', 'tree_id']);
  final iLat = col(['latitude', 'lat']);
  final iLon = col(['longitude', 'lon', 'lng']);
  final iSp = col(['species', 'type']);
  final iName = col(['name']);
  final iCrown = col(['crown_m', 'crown_diameter_m', 'crown']);
  final iAcc = col(['gps_accuracy_m', 'accuracy_m', 'accuracy']);
  if (iId < 0 || iLat < 0 || iLon < 0) {
    return const CsvImportResult(
        [], ['The header must include id, latitude and longitude.'], 0);
  }

  final out = <TreeModel>[];
  final errors = <String>[];
  final seen = <String>{};
  var skipped = 0;
  final now = DateTime.now();
  for (var r = 1; r < lines.length; r++) {
    final cells = _splitCsv(lines[r]);
    String at(int i) => (i >= 0 && i < cells.length) ? cells[i].trim() : '';
    final id = at(iId);
    final lat = double.tryParse(at(iLat));
    final lon = double.tryParse(at(iLon));
    final row = r + 1;
    if (id.isEmpty || lat == null || lon == null) {
      errors.add('Row $row: missing id, latitude or longitude.');
      continue;
    }
    if (lat < -90 || lat > 90 || lon < -180 || lon > 180) {
      errors.add('Row $row ($id): coordinates out of range.');
      continue;
    }
    if (!RegExp(r'^[A-Za-z0-9_\-\.]{1,60}$').hasMatch(id)) {
      errors.add('Row $row: id "$id" may only use letters, digits, - _ .');
      continue;
    }
    if (!seen.add(id)) {
      skipped++;
      continue;
    }
    final spText = at(iSp);
    out.add(TreeModel(
      id: id,
      name: at(iName).isNotEmpty
          ? at(iName)
          : '${spText.isEmpty ? 'Tree' : spText} $id',
      species: speciesFromText(spText),
      zone: zone,
      status: TreeStatus.offline,
      soilMoisture: 0,
      temperature: 0,
      waterLevel: 0,
      humidity: 0,
      lastWatered: null,
      moistureHistory: const [],
      plantedAt: now,
      latitude: lat,
      longitude: lon,
      sensorOnline: false,
      source: 'csv',
      gpsAccuracyM: double.tryParse(at(iAcc)),
      crownDiameterM: double.tryParse(at(iCrown)),
    ));
  }
  return CsvImportResult(out, errors, skipped);
}

/// النوع من نص حر ("Date Palm" → palm). اللي مش معروف بيبقى olive
/// (أقرب نوع عام)، والاسم الأصلي بيفضل في اسم الشجرة.
TreeSpecies speciesFromText(String s) {
  final t = s.toLowerCase();
  for (final sp in TreeSpecies.values) {
    if (t.contains(sp.name)) return sp;
  }
  if (t.contains('نخل')) return TreeSpecies.palm;
  if (t.contains('برتقال')) return TreeSpecies.orange;
  if (t.contains('ليمون')) return TreeSpecies.lemon;
  if (t.contains('تين')) return TreeSpecies.fig;
  if (t.contains('تفاح')) return TreeSpecies.apple;
  return TreeSpecies.olive;
}

List<String> _splitCsv(String line) {
  final out = <String>[];
  final b = StringBuffer();
  var q = false;
  for (var i = 0; i < line.length; i++) {
    final c = line[i];
    if (c == '"') {
      if (q && i + 1 < line.length && line[i + 1] == '"') {
        b.write('"');
        i++;
      } else {
        q = !q;
      }
    } else if (c == ',' && !q) {
      out.add(b.toString());
      b.clear();
    } else {
      b.write(c);
    }
  }
  out.add(b.toString());
  return out;
}

// ───────────────────────── طبقة الصور عالية الدقة ─────────────────────────

/// لينك tiles لصور درون / أورثوفوتو بتاعة الشركة، متخزن في settings/map
/// عشان كل الموظفين يشوفوا نفس الطبقة.
/// الشكل: https://.../{z}/{x}/{y}.png  (XYZ tiles، زي اللي بيطلعها
/// QGIS / OpenDroneMap / WebODM / MapTiler).
class MapImagery extends ChangeNotifier {
  MapImagery._();
  static final MapImagery instance = MapImagery._();

  String? url;
  String name = 'High-res imagery';
  int maxNativeZoom = 21;
  DateTime? capturedAt;

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _sub;

  bool get isSet => url != null && url!.isNotEmpty;

  DocumentReference<Map<String, dynamic>> get _doc =>
      FirebaseFirestore.instance.collection('settings').doc('map');

  void start() {
    if (_sub != null || !AppData.instance.cloudReady) return;
    _sub = _doc.snapshots().listen((s) {
      final d = s.data() ?? const {};
      url = d['imageryUrl'] as String?;
      name = (d['imageryName'] as String?) ?? 'High-res imagery';
      maxNativeZoom = (d['imageryMaxZoom'] as num?)?.toInt() ?? 21;
      final c = d['imageryCapturedAt'];
      capturedAt = c is Timestamp ? c.toDate() : null;
      notifyListeners();
    }, onError: (_) => _sub = null, onDone: () => _sub = null);
  }

  void stop() {
    _sub?.cancel();
    _sub = null;
  }

  static String? validate(String u) {
    final t = u.trim();
    if (t.isEmpty) return null;
    if (!t.startsWith('https://')) return 'The link must start with https://';
    if (!t.contains('{z}') || !t.contains('{x}') || !t.contains('{y}')) {
      return 'The link must contain {z}, {x} and {y}';
    }
    return null;
  }

  Future<void> save(
      {required String? newUrl,
      required String newName,
      required int maxZoom,
      DateTime? captured}) async {
    if (!AppData.instance.requireEdit('change the imagery layer')) return;
    url = (newUrl == null || newUrl.trim().isEmpty) ? null : newUrl.trim();
    name = newName.trim().isEmpty ? 'High-res imagery' : newName.trim();
    maxNativeZoom = maxZoom;
    capturedAt = captured;
    notifyListeners();
    if (!AppData.instance.cloudReady) return;
    try {
      await _doc.set({
        'imageryUrl': url,
        'imageryName': name,
        'imageryMaxZoom': maxNativeZoom,
        'imageryCapturedAt':
            captured == null ? null : Timestamp.fromDate(captured),
      }, SetOptions(merge: true));
    } on FirebaseException catch (e) {
      AppData.instance.showNotice(e.code == 'permission-denied'
          ? 'You do not have permission to change the imagery layer.'
          : 'Could not save: ${e.message ?? e.code}');
    }
  }
}
