import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../core/app_colors.dart';
import '../../core/app_nav.dart';
import '../../data/default_compounds.dart'
    show kDefaultCompoundId, kMadinatyZones;
import '../../data/irrigation_hub.dart';
import '../../data/mock_data.dart';
import '../../models/alert_model.dart';
import '../../models/compound_model.dart';
import '../../models/irrigation_event_model.dart';
import '../../models/sensor_node_model.dart';
import '../../models/tree_model.dart';
import '../../widgets/zone_irrigation_panel.dart' show ZoneAdviceView;
import '../irrigation/irrigation_screen.dart';
import '../tree_details/tree_details_screen.dart';
import '../../services/weather_service.dart';
import '../../data/water_ops.dart';
import 'map_tools.dart';
import 'widgets/cluster_donut.dart';
import 'widgets/map_glass.dart';

/// ============================================================
/// مصادر البيانات
///  1) assets/data/tree_data.json  → المواقع الحقيقية (id, lat, lon, species)
///  2) AppData.instance.trees      → الأشجار اللي عليها حساسات
///     (الحالة، الري، رطوبة التربة). الربط بينهم بالـ id.
///
/// شجرة من الـ JSON مالهاش سجل في AppData بتظهر على الخريطة
/// بس مفيش ليها حالة ولا ري ولا رطوبة، ومش بنخترع أرقام ليها.
/// ============================================================

/// الحد اللي تحته الشجرة تتعتبر محتاجة ري (% رطوبة تربة).
const double kIrrigationThreshold = 35;

/// true = نعرض أشجار tree_data.json الموصوفة "demonstration inventory".
/// false = نخبيها ونعرض الجرد الحقيقي بس (أشجار اتسجلت بالـ GPS / CSV / الخريطة).
/// بتتغير من قايمة الطبقات (Demo trees).
bool gShowDemoInventory = true;
String get kTreeCountLabel => gShowDemoInventory ? 'trees' : 'verified trees';

enum MapFilter { all, orange, healthy, attention, needIrrigation }

extension MapFilterX on MapFilter {
  String get label {
    switch (this) {
      case MapFilter.all:
        return 'All Trees';
      case MapFilter.orange:
        return 'Orange';
      case MapFilter.healthy:
        return 'Healthy';
      case MapFilter.attention:
        return 'Attention / Critical';
      case MapFilter.needIrrigation:
        return 'Need Irrigation';
    }
  }

  IconData get icon {
    switch (this) {
      case MapFilter.all:
        return Icons.park_rounded;
      case MapFilter.orange:
        return Icons.circle;
      case MapFilter.healthy:
        return Icons.check_circle_outline_rounded;
      case MapFilter.attention:
        return Icons.warning_amber_rounded;
      case MapFilter.needIrrigation:
        return Icons.water_drop_outlined;
    }
  }
}

/// شجرة على الخريطة = موقع حقيقي + (اختياري) سجل الحساسات.
class MapTree {
  final String id;
  final double lat;
  final double lon;
  final String species;
  final String description;
  final TreeModel? record;

  /// رطوبة مقدّرة من السينسورات القريبة (للشجرة اللي ملهاش سينسور).
  final double? estimatedMoisture;
  final int estimateSources;
  final double? estimateNearest;

  const MapTree({
    required this.id,
    required this.lat,
    required this.lon,
    required this.species,
    required this.description,
    this.record,
    this.estimatedMoisture,
    this.estimateSources = 0,
    this.estimateNearest,
  });

  MapTree withEstimate(MoistureEstimate e) => MapTree(
    id: id,
    lat: lat,
    lon: lon,
    species: species,
    description: description,
    record: record,
    estimatedMoisture: e.value,
    estimateSources: e.sources,
    estimateNearest: e.nearestMeters,
  );

  bool get isEstimated => !hasSensor && estimatedMoisture != null;

  /// الرطوبة: مقاسة (سينسور على الشجرة) أو مقدّرة (من الجيران) أو null.
  double? get moisture => hasSensor ? record!.soilMoisture : estimatedMoisture;

  bool get hasSensor => record != null && record!.sensorOnline;

  /// نقاط ملف العرض (tree_data.json) لو وصفها فيه "demonstration inventory"
  /// ما بتتعرضش كجرد حقيقي.
  bool get isDemoInventory =>
      description.toLowerCase().contains('demonstration inventory');

  bool get isVerifiedInventory => gShowDemoInventory || !isDemoInventory;

  /// قطر التاج بالمتر: المتقاس لو موجود، وإلا متوسط النوع.
  double get crownDiameter =>
      record?.crownDiameterM ?? crownDiameterFor(species);

  /// شجرة جرد (اتسجل مكانها) ومالهاش سينسور: حالتها من التقدير مش من السجل.
  bool get _surveyedOnly =>
      record != null && record!.isSurveyed && !record!.sensorOnline;

  String get title {
    if (record != null) return record!.name;
    final shortId = id.length > 4 ? id.substring(id.length - 4) : id;
    final n = id.startsWith('sz-') ? id.substring(3) : shortId;
    return '$species #$n';
  }

  bool get isOrange =>
      species.toLowerCase().contains('orange') ||
          description.toLowerCase().contains('orange') ||
          record?.species == TreeSpecies.orange;

  /// الحالة: من سجل الشجرة، أو مشتقة من الرطوبة المقدّرة.
  TreeStatus? get status {
    final r = record;
    if (r != null && !_surveyedOnly) return r.status;
    final m = estimatedMoisture;
    if (m == null) return null;
    if (m < kSoilCritical) return TreeStatus.critical;
    if (m < kSoilLow) return TreeStatus.attention;
    return TreeStatus.healthy;
  }

  bool get needsIrrigation {
    final m = moisture;
    return m != null && m < kIrrigationThreshold;
  }

  String get irrigationLabel {
    final m = moisture;
    if (m == null) return 'No data';
    final base = m < kIrrigationThreshold ? 'Needs irrigation' : 'Normal';
    return isEstimated ? '$base (estimated)' : base;
  }

  String get moistureLabel {
    final m = moisture;
    if (m == null) return 'No sensor';
    final v = '${m.toStringAsFixed(0)}%';
    return isEstimated ? '$v (estimated)' : v;
  }

  String get statusLabel {
    final r = record;
    if (r != null && !_surveyedOnly) return r.status.label;
    final s = status;
    return s == null ? 'No sensor' : '${s.label} (estimated)';
  }

  bool matches(String q) {
    final s = q.trim().toLowerCase();
    if (s.isEmpty) return true;
    return id.toLowerCase().contains(s) ||
        title.toLowerCase().contains(s) ||
        species.toLowerCase().contains(s) ||
        description.toLowerCase().contains(s) ||
        (record?.zone.toLowerCase().contains(s) ?? false);
  }

  bool passes(MapFilter f) {
    switch (f) {
      case MapFilter.all:
        return true;
      case MapFilter.orange:
        return isOrange;
      case MapFilter.healthy:
        return status == TreeStatus.healthy;
      case MapFilter.attention:
        return status == TreeStatus.attention || status == TreeStatus.critical;
      case MapFilter.needIrrigation:
        return needsIrrigation;
    }
  }
}

enum Basemap { street, satellite }

enum DrawKind { compound, zone }

class _Cluster {
  final List<MapTree> members;
  final double lat;
  final double lon;
  _Cluster._(this.members, this.lat, this.lon);

  factory _Cluster(List<MapTree> m) {
    double a = 0, b = 0;
    for (final t in m) {
      a += t.lat;
      b += t.lon;
    }
    return _Cluster._(m, a / m.length, b / m.length);
  }
}

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen>
    with SingleTickerProviderStateMixin {
  static const LatLng _defaultLocation = LatLng(30.0205, 30.9800);

  /// من الزوم ده وطالع الأشجار بتظهر لوحدها من غير تجميع.
  static const double _clusterMaxZoom = 16.8;
  double _zoomNow = 15;

  final _data = AppData.instance;
  final IrrigationHub _hub = IrrigationHub.instance;
  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode();
  final _menuScroll = ScrollController();
  final MapController _mapController = MapController();

  bool _mapReady = false;
  MapCamera? _camera;
  LatLng? _myLocation;
  Timer? _debounce;

  List<MapTree> _jsonTrees = [];
  List<MapTree> _all = []; // كل الأشجار (JSON + سجلات الحساسات)
  List<MapTree> _visible = []; // بعد الفلاتر والكمبوند والبحث
  List<Marker> _markers = [];
  List<CircleMarker> _heat = [];

  MapTree? _selected;
  MapFilter _filter = MapFilter.all;
  CompoundModel? _compound; // null = كل الكمبوندات
  String _query = '';
  bool _loading = true;
  String? _error;

  // طبقات GIS
  Basemap _basemap = Basemap.satellite;
  // ما نعرضش نقاط مولّدة كأنها مسح ميداني أول ما الخريطة تفتح.
  bool _showTrees = true;
  bool _showCompounds = true;
  bool _showDensity = false;
  bool _showSensors = true;
  bool _showZones = false;
  bool _showMoisture = false;

  List<Polygon> _moistureCells = [];

  // سينسور / منطقة ري مختارة، ووضع تحديد مكان سينسور
  SensorNode? _selectedNode;
  CompoundModel? _zone;
  bool _placingSensor = false;
  DrawKind _drawKind = DrawKind.compound;

  // أول ما الخريطة تفتح بتختار الكمبوند الافتراضي مرة واحدة
  bool _initialApplied = false;

  // رسم كمبوند جديد
  bool _drawing = false;
  final List<LatLng> _draft = [];

  // ───── المرحلة 1: لايف + تاج + جرد حقيقي + صور + أدوات ─────
  final MapImagery _imagery = MapImagery.instance;
  bool _showImagery = true; // بتظهر بس لو فيه لينك متسجل
  bool _showCoverage = false; // مدى السينسورات (300 م)
  bool _showAlerts = true; // التنبيهات دبابيس
  bool _colorBySpecies = false;
  bool _placingTree = false;
  bool _measuring = false;
  final List<LatLng> _ruler = [];
  WeatherSummary? _weather;
  Timer? _ticker; // بيحدّث "من كام دقيقة" و"فاضل كام دقيقة"
  // النبضة بتشتغل بس لما فيه ري شغال أو قراية لسه واصلة (عشان ما نرسمش 60 مرة
  // في الثانية على الفاضي).
  late final AnimationController _pulse = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1600));

  void _syncPulse() {
    final now = DateTime.now();
    final need = _hub.events.any((e) => e.isActive) ||
        _hub.nodes.any((n) =>
        n.updatedAt != null && now.difference(n.updatedAt!).inSeconds < 90);
    if (need && !_pulse.isAnimating) {
      _pulse.repeat();
    } else if (!need && _pulse.isAnimating) {
      _pulse.stop();
    }
  }

  bool get _toolActive =>
      _measuring ||
          _placingTree ||
          _placingSensor ||
          _drawing ||
          _placingValve ||
          _drawingPipe;

  // ───── المرحلة 2 ─────
  final WaterOps _ops = WaterOps.instance;
  bool _showValves = true;
  bool _showSchedule = true;
  bool _showEt = false;
  bool _replay = false;
  double _replayHours = 0; // كام ساعة لورا (0 = دلوقتي)
  Timer? _playTimer;
  Map<String, double>? _travelValues; // قيم السينسورات وقت الشريط
  bool _placingValve = false;
  bool _drawingPipe = false;
  Valve? _pipeValve;
  final List<LatLng> _pipeDraft = [];
  Valve? _selectedValve;
  int _whatIfMinutes = 15;
  List<DemandTree> _demandTrees = const [];
  Map<String, ZoneDemand> _demand = const {};

  double get _maxZoom => _showImagery && _imagery.isSet ? 21 : 19;

  @override
  void initState() {
    super.initState();
    _data.addListener(_refresh); // الحساسات أو الكمبوندات أو الري اتغيروا → حدّث
    _imagery.addListener(_onImagery);
    _imagery.start();
    AppNav.instance.searchQuery.addListener(_onNavQuery);
    AppNav.instance.compoundRequest.addListener(_onNavCompound);
    _ticker = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) _refresh();
    });
    _loadTrees();
    _loadWeather();
  }

  @override
  void dispose() {
    _data.removeListener(_refresh);
    _imagery.removeListener(_onImagery);
    _ticker?.cancel();
    _playTimer?.cancel();
    _pulse.dispose();
    AppNav.instance.searchQuery.removeListener(_onNavQuery);
    AppNav.instance.compoundRequest.removeListener(_onNavCompound);
    _debounce?.cancel();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    _menuScroll.dispose();
    super.dispose();
  }

  /// بحث الهيدر العام بيوصل هنا.
  void _onNavQuery() {
    final q = AppNav.instance.searchQuery.value;
    if (q == _query) return;
    _searchCtrl.text = q;
    _onQueryChanged(q);
  }

  /// اختيار منطقة من قايمة الهيدر.
  void _onNavCompound() {
    final id = AppNav.instance.compoundRequest.value;
    if (id == null) return;
    AppNav.instance.compoundRequest.value = null;
    if (id.isEmpty) {
      _showAllAreas();
      return;
    }
    for (final c in _data.compounds) {
      if (c.id == id) {
        _zone = null;
        _selectCompound(c);
        return;
      }
    }
  }

  void _showAllAreas() {
    _zone = null;
    _selectedNode = null;
    _selectCompound(null);
  }

  // ───────────────────────── Data ─────────────────────────

  Future<void> _loadTrees() async {
    try {
      final raw = await rootBundle.loadString('assets/data/tree_data.json');
      final list = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
      _jsonTrees = list
          .map((j) => MapTree(
        id: j['id'].toString(),
        lat: (j['lat'] as num).toDouble(),
        lon: (j['lon'] as num).toDouble(),
        species: (j['species'] ?? 'Tree').toString(),
        description: (j['description'] ?? '').toString(),
      ))
          .toList();
      _error = null;
    } catch (e) {
      debugPrint('Tree loading error: $e');
      _error = 'Could not load tree locations.\n'
          'Check that assets/data/tree_data.json exists and is listed in pubspec.yaml.';
    }
    _loading = false;
    _refresh();
  }

  /// كل الأشجار: اللي في الـ JSON (مع سجلها لو موجود) + أشجار الحساسات.

  List<MapTree> _allTrees() {
    final byId = {for (final t in _data.trees) t.id: t};
    final jsonIds = <String>{};
    final result = <MapTree>[];

    for (final t in _jsonTrees) {
      jsonIds.add(t.id);
      final rec = byId[t.id];
      result.add(rec == null
          ? t
          : MapTree(
          id: t.id,
          lat: t.lat,
          lon: t.lon,
          species: t.species,
          description: t.description,
          record: rec));
    }

    for (final rec in _data.trees) {
      if (jsonIds.contains(rec.id)) continue;
      result.add(MapTree(
        id: rec.id,
        lat: rec.latitude,
        lon: rec.longitude,
        species: rec.species.label,
        description: '',
        record: rec,
      ));
    }
    return result;
  }

  void _refresh() {
    if (!mounted) return;
    _imagery.start(); // بتشتغل مرة واحدة أول ما Firestore يبقى جاهز
    _syncPulse();
    final at = _travelAt;
    _travelValues = at == null ? null : _ops.nodeMoistureAt(at);
    _all = _withEstimates(_allTrees());
    _demandTrees = [
      for (final t in _all)
        if (t.isVerifiedInventory)
          DemandTree(t.lat, t.lon, t.species, t.crownDiameter)
    ];
    _demand = _ops.demandByZone(_demandTrees);

    if (!_initialApplied &&
        !_loading &&
        _mapReady &&
        _data.compounds.isNotEmpty) {
      _initialApplied = true;
      _applyInitialCompound();
    }

    // الكمبوند اتمسح؟ ارجع لـ "كل الكمبوندات"
    final current = _compound;
    if (current != null && !_data.compounds.any((c) => c.id == current.id)) {
      _compound = null;
    }

    final zoneNow = _zone;
    if (zoneNow != null && !_hub.zones.any((z) => z.id == zoneNow.id)) {
      _zone = null;
    }
    final nodeNow = _selectedNode;
    if (nodeNow != null && !_hub.nodes.any((n) => n.id == nodeNow.id)) {
      _selectedNode = null;
    }

    final comp = _compound;
    _visible = _all
        .where((t) =>
    t.passes(_filter) &&
        t.matches(_query) &&
        (comp == null || comp.contains(t.lat, t.lon)))
        .toList();

    // لو الشجرة المختارة اتفلترت بره، اقفل الكارت
    final sel = _selected;
    if (sel != null && !_visible.any((t) => t.id == sel.id)) _selected = null;

    _rebuildLayers();
  }

  /// الأشجار اللي ملهاش سينسور بتاخد رطوبة مقدّرة (IDW) من السينسورات القريبة.
  List<MapTree> _withEstimates(List<MapTree> trees) {
    if (!_hasEstimates) return trees;
    return [
      for (final t in trees)
        if (t.hasSensor) t else _estimated(t)
    ];
  }

  MapTree _estimated(MapTree t) {
    final e = _estimate(t.lat, t.lon);
    return e == null ? t : t.withEstimate(e);
  }

  void _select(MapTree? t) {
    _selected = t;
    if (t != null) {
      _selectedNode = null;
      _selectedValve = null;
      _zone = null;
    }
    _rebuildLayers();
  }

  // ───────────────────────── GIS layers (تجميع + كثافة) ─────────────────────────

  /// بيقسّم الأشجار على شبكة خلاياها [cellPx] بكسل على الشاشة.
  List<_Cluster> _group(List<MapTree> trees, double zoom, double cellPx) {
    final cell = cellPx * 360 / (256 * math.pow(2, zoom));
    final cells = <String, List<MapTree>>{};
    for (final t in trees) {
      final key = '${(t.lat / cell).floor()}:${(t.lon / cell).floor()}';
      (cells[key] ??= <MapTree>[]).add(t);
    }
    return [for (final m in cells.values) _Cluster(m)];
  }

  void _rebuildLayers() {
    final cam = _camera;
    final markers = <Marker>[];
    final heat = <CircleMarker>[];
    final cells = <Polygon>[];
    final leaders = <Polyline>[];

    // خريطة حرارية للرطوبة (مقدّرة، وبس جوه 300 م من سينسور حديث)
    if (cam != null &&
        _showMoisture &&
        cam.zoom >= 12 &&
        _hasEstimates) {
      final b = cam.visibleBounds;
      const nx = 30, ny = 20;
      final dLat = (b.north - b.south) / ny;
      final dLon = (b.east - b.west) / nx;
      for (var r = 0; r < ny; r++) {
        for (var c = 0; c < nx; c++) {
          final la0 = b.south + r * dLat;
          final lo0 = b.west + c * dLon;
          final est = _estimate(la0 + dLat / 2, lo0 + dLon / 2);
          if (est == null) continue;
          cells.add(Polygon(
            points: [
              LatLng(la0, lo0),
              LatLng(la0, lo0 + dLon),
              LatLng(la0 + dLat, lo0 + dLon),
              LatLng(la0 + dLat, lo0),
            ],
            color: moistureColor(est.value).withOpacity(0.5),
          ));
        }
      }
    }

    if (cam != null && _visible.isNotEmpty) {
      final zoom = cam.zoom;
      _zoomNow = zoom;
      final b = cam.visibleBounds;
      final latPad = (b.north - b.south) * 0.2;
      final lonPad = (b.east - b.west) * 0.2;

      // بنرسم اللي في الشاشة بس (+ هامش) عشان نفضل خفاف
      final inView = _visible
          .where((t) => t.isVerifiedInventory)
          .where((t) =>
      t.lat >= b.south - latPad &&
          t.lat <= b.north + latPad &&
          t.lon >= b.west - lonPad &&
          t.lon <= b.east + lonPad)
          .toList();

      if (_showDensity) {
        final groups = _group(inView, zoom, 70);
        final maxCount =
        groups.fold<int>(1, (m, g) => math.max(m, g.members.length));
        for (final g in groups) {
          final x = g.members.length / maxCount;
          heat.add(CircleMarker(
            point: LatLng(g.lat, g.lon),
            radius: 38,
            useRadiusInMeter: false,
            color: _heatColor(x).withOpacity(0.38),
          ));
        }
      }

      if (_showTrees) {
        if (zoom >= _crownZoom) {
          markers.addAll(inView.map(_buildMarker)); // التاج بحجمه الحقيقي
        } else if (_treesAsNodes && inView.length <= 3000) {
          markers.addAll(_nodeMarkers(cam, inView, leaders));
        } else if (zoom >= _clusterMaxZoom) {
          markers.addAll(inView.map(_buildMarker));
        } else {
          for (final g in _group(inView, zoom, 72)) {
            markers.add(g.members.length == 1
                ? _buildMarker(g.members.first)
                : _buildClusterMarker(g));
          }
        }
        final sel = _selected;
        if (sel != null && sel.isVerifiedInventory) {
          markers.add(_treesAsNodes && zoom < _crownZoom
              ? _pinMarker(sel, selected: true)
              : _buildMarker(sel, highlighted: true));
          // في الديسكتوب: popup فوق الشجرة المختارة
          if (_desktopLayout) markers.add(_popupMarker(sel));
        }
      }
    }

    if (!mounted) return;
    setState(() {
      _markers = markers;
      _heat = heat;
      _moistureCells = cells;
      _leaders = leaders;
    });
  }

  // ───────── كل شجرة دبوس لوحدها (زي خرايط Google / ArcGIS) ─────────

  /// أقل مسافة بين دبوسين على الشاشة (بكسل).
  static const double _pinGap = 58;

  /// دبوس لكل شجرة، بمسافة ثابتة. لو شجر كتير في نفس الحتة على الشاشة:
  /// دبوس واحد عليه رقم (+3)، ولما تقرّب بيفكّوا. الحرجة بتظهر الأول.
  /// مكان الدبوس = مكان الشجرة بالظبط (سن الدبوس).
  List<Marker> _nodeMarkers(
      MapCamera cam, List<MapTree> trees, List<Polyline> leaders) {
    _alertedIds = {for (final a in _data.unreadAlerts) a.treeId};
    int rank(MapTree t) => _alertedIds.contains(t.id)
        ? -1
        : switch (t.status) {
      TreeStatus.critical => 0,
      TreeStatus.attention => 1,
      TreeStatus.healthy => 2,
      _ => 3,
    };
    final sorted = [...trees]..sort((a, b) => rank(a).compareTo(rank(b)));
    final pins = <MapTree>[];
    final extra = <int>[];
    final screen = <math.Point<double>>[];
    final grid = <int, List<int>>{};
    int key(int x, int y) => x * 100003 + y;
    for (final t in sorted) {
      final p = cam.latLngToScreenPoint(LatLng(t.lat, t.lon));
      final gx = (p.x / _pinGap).floor();
      final gy = (p.y / _pinGap).floor();
      int? near;
      for (var dx = -1; dx <= 1 && near == null; dx++) {
        for (var dy = -1; dy <= 1 && near == null; dy++) {
          for (final i in grid[key(gx + dx, gy + dy)] ?? const <int>[]) {
            if (screen[i].distanceTo(p) < _pinGap) {
              near = i;
              break;
            }
          }
        }
      }
      if (near != null) {
        extra[near]++;
        continue;
      }
      grid.putIfAbsent(key(gx, gy), () => []).add(pins.length);
      pins.add(t);
      extra.add(0);
      screen.add(p);
    }
    return [
      for (var i = 0; i < pins.length; i++) _pinMarker(pins[i], extra: extra[i])
    ];
  }

  /// الشجر اللي عليه تنبيه مش مقروء: بياخد علامة ! على الدبوس نفسه
  /// بدل دبوس أحمر تاني فوقه.
  Set<String> _alertedIds = const {};

  Marker _pinMarker(MapTree t, {int extra = 0, bool selected = false}) {
    final c = _colorBySpecies ? speciesColor(t.species) : _color(t);
    final alerted = _showAlerts && _alertedIds.contains(t.id);
    final k = selected ? 1.35 : 1.0;
    final w = 28.0 * k, h = 38.0 * k;
    return Marker(
      point: LatLng(t.lat, t.lon),
      width: w + 16,
      height: h + 8,
      alignment: Alignment.topCenter, // سن الدبوس على مكان الشجرة
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (_toolActive) return;
          if (extra > 0 && _mapReady) {
            // دبوس فيه كذا شجرة: قرّب عليه فيفكّوا
            _mapController.move(LatLng(t.lat, t.lon),
                math.min(_zoomNow + 2, _crownZoom));
            return;
          }
          _select(t);
        },
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned(
            left: 8,
            top: 8,
            width: w,
            height: h,
            child: CustomPaint(
              painter: _PinPainter(c),
              child: Align(
                alignment: const Alignment(0, -0.42),
                child: Icon(Icons.park_rounded, size: 14 * k, color: c),
              ),
            ),
          ),
          if (alerted)
            Positioned(
              left: 0,
              top: 0,
              child: Container(
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  color: AppColors.critical,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                child: const Icon(Icons.priority_high_rounded,
                    size: 11, color: Colors.white),
              ),
            ),
          if (extra > 0)
            Positioned(
              right: 0,
              top: 0,
              child: Container(
                constraints: const BoxConstraints(minWidth: 18),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: const Color(0xFF1D2A22),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                child: Text('+$extra',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w800)),
              ),
            ),
        ]),
      ),
    );
  }

  Color _heatColor(double x) {
    const green = Color(0xFF2E9E4F);
    const yellow = Color(0xFFE2A93A);
    const red = Color(0xFFE05A4E);
    return x < 0.5
        ? Color.lerp(green, yellow, x * 2)!
        : Color.lerp(yellow, red, (x - 0.5) * 2)!;
  }

  /// من الزوم ده وطالع الشجرة بتترسم دايرة بحجم تاجها الحقيقي.
  static const double _crownZoom = 18;

  Marker _buildMarker(MapTree t, {bool highlighted = false}) {
    final c = _colorBySpecies ? speciesColor(t.species) : _color(t);
    final z = _zoomNow;
    if (z >= _crownZoom) return _crownMarker(t, c, highlighted);
    // حجم العلامة حسب التكبير: لما نصغّر بتبقى نقطة صغيرة عشان ما يتلزقوش.
    final size = highlighted
        ? 38.0
        : (z >= 17.4 ? 16.0 : 12.0);
    final showIcon = highlighted;
    final shortId = t.id.startsWith('sz-') ? t.id.substring(3) : t.id;
    return Marker(
      point: LatLng(t.lat, t.lon),
      width: size,
      height: size,
      alignment: Alignment.center,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (_drawing || _measuring || _placingTree) return;
          _select(t);
        },
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: c,
                shape: BoxShape.circle,
                border: Border.all(
                    color: Colors.white,
                    width: highlighted ? 3 : (size >= 24 ? 2 : 1.5)),
                boxShadow: highlighted
                    ? [
                  BoxShadow(
                      color: c.withOpacity(.45),
                      blurRadius: 14,
                      spreadRadius: 5)
                ]
                    : [
                  BoxShadow(
                      color: Colors.black.withOpacity(.28), blurRadius: 3)
                ],
              ),
              child: showIcon
                  ? Icon(Icons.park_rounded,
                  color: Colors.white, size: highlighted ? 21 : 14)
                  : null,
            ),
            if (highlighted && !_desktopLayout)
              Positioned(
                bottom: size + 8,
                left: -60,
                right: -60,
                child: Center(
                  child: Container(
                    padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: [
                        BoxShadow(
                            color: Colors.black.withOpacity(.25),
                            blurRadius: 6)
                      ],
                    ),
                    child: Text('Tree #$shortId',
                        style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12.5,
                            color: Colors.black87)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// الشجرة بحجم تاجها: قطر التاج بالمتر ÷ متر لكل بكسل.
  Marker _crownMarker(MapTree t, Color c, bool highlighted) {
    final mpp = metersPerPixel(t.lat, _zoomNow);
    final d = (t.crownDiameter / mpp).clamp(10.0, 320.0).toDouble();
    final box = d + (highlighted ? 16 : 0);
    return Marker(
      point: LatLng(t.lat, t.lon),
      width: box,
      height: box,
      alignment: Alignment.center,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (_drawing || _measuring || _placingTree) return;
          _select(t);
        },
        child: Center(
          child: Container(
            width: d,
            height: d,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              // تدرّج من النص للأطراف عشان يبان زي تاج الشجرة
              gradient: RadialGradient(colors: [
                c.withOpacity(highlighted ? .75 : .55),
                c.withOpacity(highlighted ? .45 : .25),
              ]),
              border: Border.all(
                  color: highlighted ? Colors.white : c,
                  width: highlighted ? 3 : 1.6),
              boxShadow: highlighted
                  ? [BoxShadow(color: c.withOpacity(.6), blurRadius: 16)]
                  : null,
            ),
            child: Center(
              // الجذع: نقطة صغيرة في النص = مكان الشجرة بالظبط
              child: Container(
                width: 5,
                height: 5,
                decoration: const BoxDecoration(
                    color: Colors.white, shape: BoxShape.circle),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Marker _buildClusterMarker(_Cluster g) {
    final n = g.members.length;
    final size = n < 10 ? 40.0 : (n < 100 ? 46.0 : (n < 1000 ? 52.0 : 58.0));
    final label = n >= 1000 ? '${(n / 1000).toStringAsFixed(1)}k' : '$n';
    int count(TreeStatus? s) => g.members.where((t) => t.status == s).length;
    return Marker(
      point: LatLng(g.lat, g.lon),
      width: size,
      height: size,
      child: GestureDetector(
        onTap: () {
          if (_drawing || _measuring || _placingTree) return;
          _zoomToCluster(g);
        },
        child: ClusterDonut(
          label: label,
          size: size,
          parts: [
            MapEntry(count(TreeStatus.healthy), AppColors.healthy),
            MapEntry(count(TreeStatus.attention), AppColors.attention),
            MapEntry(count(TreeStatus.critical), AppColors.critical),
            MapEntry(count(TreeStatus.offline), AppColors.offline),
            MapEntry(count(null), MapPalette.noData),
          ],
        ),
      ),
    );
  }

  void _zoomToCluster(_Cluster g) {
    if (!_mapReady) return;
    final pts = g.members.map((t) => LatLng(t.lat, t.lon)).toList();
    try {
      _mapController.fitCamera(CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(pts),
        padding: const EdgeInsets.all(60),
        maxZoom: 19,
      ));
    } catch (_) {/* الخريطة لسه بتتجهز */}
  }

  Color _color(MapTree t) {
    switch (t.status) {
      case TreeStatus.healthy:
        return AppColors.healthy;
      case TreeStatus.attention:
        return AppColors.attention;
      case TreeStatus.critical:
        return AppColors.critical;
      case TreeStatus.offline:
        return AppColors.offline;
      case null:
        return const Color(0xFF7FA3B0); // مفيش قراءة: لون محايد مش أخضر
    }
  }

  // ───────────────────────── Actions ─────────────────────────

  // ───────────────────────── Compounds (مناطق) ─────────────────────────

  /// بيفتح الخريطة على الكمبوند (اللي اخترته آخر مرة، أو الافتراضي).
  void _applyInitialCompound() {
    final id = _data.selectedCompoundId;
    if (id == '') return; // انت اخترت "كل الكمبوندات" قبل كده
    CompoundModel? target;
    if (id != null) {
      for (final c in _data.compounds) {
        if (c.id == id) target = c;
      }
    }
    if (target == null) {
      for (final c in _data.compounds) {
        if (c.id == kDefaultCompoundId) target = c;
      }
      target ??= _data.compounds.first;
    }
    final chosen = target;
    _compound = chosen;
    _data.selectedCompoundId = chosen.id;
    AppNav.instance.activeCompoundId.value = chosen.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fitCompound(chosen);
    });
  }

  void _selectCompound(CompoundModel? c) {
    _compound = c;
    _data.selectedCompoundId = c?.id ?? '';
    AppNav.instance.activeCompoundId.value = c?.id ?? '';
    _refresh();
    if (c != null) _fitCompound(c);
  }

  List<LatLng> _compoundPoints(CompoundModel c) {
    if (c.isPolygon) return [for (final p in c.polygon) LatLng(p.lat, p.lon)];
    final dLat = c.radiusMeters / 111320;
    final dLon =
        c.radiusMeters / (111320 * math.cos(c.latitude * math.pi / 180));
    return [
      LatLng(c.latitude - dLat, c.longitude - dLon),
      LatLng(c.latitude + dLat, c.longitude + dLon),
    ];
  }

  void _fitCompound(CompoundModel c) {
    if (!_mapReady) return;
    try {
      _mapController.fitCamera(CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(_compoundPoints(c)),
        padding: const EdgeInsets.all(50),
        maxZoom: 19,
      ));
    } catch (_) {/* الخريطة لسه بتتجهز */}
  }

  Future<void> _deleteSelectedCompound() async {
    final c = _compound;
    if (c == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete "${c.name}"?'),
        content: const Text('The trees are not deleted, only the compound area.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    _data.deleteCompound(c.id);
    _selectCompound(null);
  }

  void _startDrawing([DrawKind kind = DrawKind.compound]) {
    setState(() {
      _drawKind = kind;
      _drawing = true;
      _placingSensor = false;
      _draft.clear();
      _selected = null;
      _selectedNode = null;
      _zone = null;
    });
    _rebuildLayers();
  }

  void _undoPoint() {
    if (_draft.isEmpty) return;
    setState(() => _draft.removeLast());
  }

  void _cancelDrawing() {
    setState(() {
      _drawing = false;
      _draft.clear();
    });
  }

  List<CompoundPoint> get _draftPoints =>
      [for (final p in _draft) CompoundPoint(p.latitude, p.longitude)];

  Future<void> _finishDrawing() async {
    if (_draft.length < 3) return;
    final points = _draftPoints;
    final area = CompoundModel.polygonAreaM2(points);
    final nameCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_drawKind == DrawKind.zone
            ? 'Save irrigation zone'
            : 'Save compound'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: nameCtrl,
              autofocus: true,
              decoration: InputDecoration(
                  labelText:
                  _drawKind == DrawKind.zone ? 'Zone name' : 'Compound name'),
            ),
            const SizedBox(height: 14),
            Text('${points.length} points  •  ${_fmtArea(area)}',
                style: const TextStyle(
                    fontSize: 13, color: AppColors.textGrey)),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Back')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save')),
        ],
      ),
    );

    final name = nameCtrl.text.trim();
    nameCtrl.dispose();
    if (ok != true || name.isEmpty) return; // لسه في وضع الرسم

    final isZone = _drawKind == DrawKind.zone;
    final c = CompoundModel.polygonal(
      id: '${isZone ? 'zone' : 'comp'}_${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      points: points,
    );
    if (isZone) {
      _hub.addZone(c);
    } else {
      _data.addCompound(c);
    }
    setState(() {
      _drawing = false;
      _draft.clear();
    });
    if (isZone) {
      _selectZone(c);
    } else {
      _selectCompound(c);
    }
  }

  String _fmtArea(double m2) => m2 >= 10000
      ? '${(m2 / 10000).toStringAsFixed(2)} ha'
      : '${m2.toStringAsFixed(0)} m²';

  String _fmtDistance(double m) => m >= 1000
      ? '${(m / 1000).toStringAsFixed(1)} km'
      : '${m.toStringAsFixed(0)} m';

  void _toast(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  // ───────────────────────── Actions ─────────────────────────

  void _setFilter(MapFilter f) {
    _filter = f;
    _refresh();
    _fitToVisible();
  }

  void _onQueryChanged(String q) {
    _query = q;
    _refresh();
  }

  /// اضغط على نتيجة بحث أو Enter: روح للشجرة وحدّدها.
  Future<void> _focusTree(MapTree t) async {
    _searchFocus.unfocus();
    _select(t);
    if (_mapReady) _mapController.move(LatLng(t.lat, t.lon), 18.5);
  }

  Future<void> _fitToVisible() async {
    if (!_mapReady || _visible.isEmpty) return;
    if (_visible.length == 1) return _focusTree(_visible.first);
    try {
      _mapController.fitCamera(CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(
            [for (final t in _visible) LatLng(t.lat, t.lon)]),
        padding: const EdgeInsets.all(70),
        maxZoom: 19,
      ));
    } catch (_) {/* الخريطة لسه بتتجهز */}
  }

  /// أقرب شجرة محتاجة ري (من موقعك، أو من نص الخريطة لو الموقع مش متاح).
  void _nearestThirsty() {
    final thirsty = _all.where((t) => t.needsIrrigation).toList();
    if (thirsty.isEmpty) {
      _toast('No trees need irrigation right now.');
      return;
    }
    final from = _myLocation ??
        (_mapReady ? _mapController.camera.center : _defaultLocation);
    MapTree? best;
    double bestD = double.infinity;
    for (final t in thirsty) {
      final d = CompoundModel.distanceMeters(
          from.latitude, from.longitude, t.lat, t.lon);
      if (d < bestD) {
        bestD = d;
        best = t;
      }
    }
    final target = best!;
    // لو الفلاتر مخبياها، صفّيهم الأول
    if (!_visible.any((t) => t.id == target.id)) {
      _filter = MapFilter.all;
      _compound = null;
      _query = '';
      _searchCtrl.clear();
      _refresh();
    }
    _focusTree(target);
    _toast('${target.title} is ${_fmtDistance(bestD)} away'
        '${_myLocation == null ? ' (from the map center)' : ''}.');
  }

  /// بيصدّر اللي ظاهر على الخريطة GeoJSON وينسخه (QGIS / geojson.io).
  Future<void> _copyGeoJson() async {
    final features = <Map<String, dynamic>>[];

    for (final c in _data.compounds) {
      List<List<double>> ring;
      if (c.isPolygon) {
        ring = [for (final p in c.polygon) [p.lon, p.lat]];
      } else {
        ring = [
          for (int i = 0; i < 48; i++)
            [
              c.longitude +
                  c.radiusMeters *
                      math.cos(i * math.pi / 24) /
                      (111320 * math.cos(c.latitude * math.pi / 180)),
              c.latitude + c.radiusMeters * math.sin(i * math.pi / 24) / 111320,
            ]
        ];
      }
      ring.add(ring.first); // الحلقة لازم تتقفل
      features.add({
        'type': 'Feature',
        'geometry': {
          'type': 'Polygon',
          'coordinates': [ring],
        },
        'properties': {
          'kind': 'compound',
          'name': c.name,
          'area_m2': c.areaSquareMeters.round(),
        },
      });
    }

    for (final t in _visible) {
      features.add({
        'type': 'Feature',
        'geometry': {
          'type': 'Point',
          'coordinates': [t.lon, t.lat],
        },
        'properties': {
          'kind': 'tree',
          'id': t.id,
          'name': t.title,
          'species': t.species,
          'status': t.statusLabel,
          'soil_moisture': t.hasSensor ? t.record!.soilMoisture : null,
          'irrigation': t.irrigationLabel,
        },
      });
    }

    final text = jsonEncode({'type': 'FeatureCollection', 'features': features});
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    _toast('GeoJSON copied (${features.length} features). '
        'Paste it in QGIS or geojson.io.');
  }

  Future<void> _goToMyLocation() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        await Geolocator.openLocationSettings();
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return;
      }
      final p = await Geolocator.getCurrentPosition();
      final here = LatLng(p.latitude, p.longitude);
      setState(() => _myLocation = here);
      if (_mapReady) _mapController.move(here, 17);
    } catch (e) {
      debugPrint('Location error: $e');
    }
  }

  void _openDetails(MapTree t) {
    final rec = t.record;
    if (rec == null) return;
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => TreeDetailsScreen(treeId: rec.id)));
  }

  // ═══════════════════ المرحلة 1: لايف، جرد حقيقي، صور، أدوات ═══════════════════

  void _onImagery() {
    if (mounted) setState(() {});
  }

  Future<void> _loadWeather() async {
    final w = await WeatherService.instance
        .today(_defaultLocation.latitude, _defaultLocation.longitude);
    if (mounted) setState(() => _weather = w);
  }

  bool get _rainSoon {
    final w = _weather;
    return w != null &&
        (w.precipitationProbability >= 60 || w.precipitationMm >= 2);
  }

  static String _sinceLabel(DateTime t) {
    final a = DateTime.now().difference(t);
    if (a.inSeconds < 60) return 'just now';
    if (a.inMinutes < 60) return '${a.inMinutes} min ago';
    if (a.inHours < 48) return '${a.inHours} h ago';
    return '${a.inDays} d ago';
  }

  String _zoneNameAt(double lat, double lon) {
    for (final c in _data.compounds) {
      if (c.contains(lat, lon)) return c.name;
    }
    return '';
  }

  // ───────── الري لايف ─────────

  /// المناطق اللي بتتروي دلوقتي (أو مستنية المحبس يفتح).
  List<MapEntry<CompoundModel, IrrigationEvent>> _activeZones() {
    final out = <MapEntry<CompoundModel, IrrigationEvent>>[];
    final at = _travelAt;
    final past = at == null ? null : _ops.eventsActiveAt(at);
    for (final z in _hub.zones) {
      IrrigationEvent? e;
      if (past == null) {
        e = _hub.activeEventFor(z.id);
      } else {
        for (final x in past) {
          if (x.zoneId == z.id) e = x;
        }
      }
      if (e != null) out.add(MapEntry(z, e));
    }
    return out;
  }

  String _eventLabel(IrrigationEvent e) {
    if (_travelAt != null) return 'Irrigating (${e.durationMinutes} min)';
    if (e.status == IrrigationStatus.running) {
      final start = e.startedAt ?? e.requestedAt;
      final left = start
          .add(Duration(minutes: e.durationMinutes))
          .difference(DateTime.now())
          .inMinutes;
      return left <= 0 ? 'Irrigating · finishing' : 'Irrigating · $left min left';
    }
    return 'Waiting for the valve…';
  }

  double _litersToday(String zoneId) => _hub.todayEvents
      .where((e) => e.zoneId == zoneId)
      .fold<double>(0, (s, e) => s + e.liters(_hub.flowLitersPerMinute));

  static const Color _irrigBlue = Color(0xFF1E88E5);

  List<Widget> _liveZoneLayers() {
    final active = _activeZones();
    if (active.isEmpty) return const [];
    return [
      AnimatedBuilder(
        animation: _pulse,
        builder: (context, _) {
          final k = .5 + .5 * math.sin(_pulse.value * 2 * math.pi);
          return PolygonLayer(polygons: [
            for (final a in active)
              if (a.key.isPolygon)
                Polygon(
                  points: [for (final p in a.key.polygon) LatLng(p.lat, p.lon)],
                  color: _irrigBlue.withOpacity(
                      a.value.status == IrrigationStatus.running
                          ? .20 + .18 * k
                          : .12),
                  borderColor: _irrigBlue,
                  borderStrokeWidth: 3,
                ),
          ]);
        },
      ),
      CircleLayer(circles: [
        for (final a in active)
          if (!a.key.isPolygon)
            CircleMarker(
              point: LatLng(a.key.latitude, a.key.longitude),
              radius: a.key.radiusMeters,
              useRadiusInMeter: true,
              color: _irrigBlue.withOpacity(.25),
              borderColor: _irrigBlue,
              borderStrokeWidth: 3,
            ),
      ]),
    ];
  }

  /// ليبل "Irrigating…" فوق كل الدبابيس عشان مايتغطّاش.
  Widget _liveZoneLabels() {
    final active = _activeZones();
    if (active.isEmpty) return const SizedBox.shrink();
    return IgnorePointer(
      child: MarkerLayer(markers: [
        for (final a in active)
          Marker(
            point: LatLng(a.key.latitude, a.key.longitude),
            width: 360,
            height: 36,
            child: Center(
              child: _mapLabel(
                icon: Icons.water_drop_rounded,
                color: _irrigBlue,
                text: '${a.key.name} · ${_eventLabel(a.value)}',
                filled: true,
              ),
            ),
          ),
      ]),
    );
  }

  Widget _mapLabel(
      {required IconData icon,
        required Color color,
        required String text,
        bool filled = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: filled ? color : Colors.black.withOpacity(.62),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withOpacity(.85), width: 1.2),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(.25), blurRadius: 6),
        ],
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 14, color: filled ? Colors.white : color),
        const SizedBox(width: 5),
        Flexible(
          child: Text(text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700)),
        ),
      ]),
    );
  }

  // ───────── السينسورات: مدى التغطية + الصحة + النبضة ─────────

  static const Color _coverageColor = Color(0xFF38BDF8);

  Widget _coverageLayer() => CircleLayer(circles: [
    for (final n in _hub.nodes)
      CircleMarker(
        point: LatLng(n.lat, n.lon),
        radius: IrrigationHub.maxEstimateMeters,
        useRadiusInMeter: true,
        color: (n.isFresh ? _coverageColor : AppColors.offline)
            .withOpacity(.08),
        borderColor: (n.isFresh ? _coverageColor : AppColors.offline)
            .withOpacity(.75),
        borderStrokeWidth: 1.5,
      ),
  ]);

  /// عدد الأشجار اللي مفيش سينسور شغال في حدود 300 م منها.
  int _uncoveredTrees() {
    final fresh = _hub.nodes.where((n) => n.isFresh).toList();
    var c = 0;
    for (final t in _visible) {
      if (!t.isVerifiedInventory || t.hasSensor) continue;
      final near = fresh.any((n) =>
      CompoundModel.distanceMeters(t.lat, t.lon, n.lat, n.lon) <=
          IrrigationHub.maxEstimateMeters);
      if (!near) c++;
    }
    return c;
  }

  Widget _sensorDot(SensorNode n) {
    final sel = _selectedNode?.id == n.id;
    final tv = _travelValues;
    final past = tv?[n.id];
    final stale = tv == null && n.hasReading && !n.isFresh;
    final color = tv != null
        ? (past == null ? AppColors.offline : moistureColor(past))
        : n.isFresh
        ? moistureColor(n.soilMoisture!)
        : (stale ? AppColors.critical : AppColors.offline);
    final t = n.updatedAt;
    final justNow = tv == null &&
        t != null &&
        DateTime.now().difference(t).inSeconds < 90;
    final dot = Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(
          color: sel ? AppColors.dark : Colors.white,
          width: sel ? 4 : 3,
        ),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(.3), blurRadius: 6),
        ],
      ),
      child: Icon(
          stale ? Icons.priority_high_rounded : Icons.sensors_rounded,
          size: 17,
          color: Colors.white),
    );
    if (!justNow) return dot;
    // قراية جديدة وصلت: دايرة بتكبر وتختفي
    return Stack(alignment: Alignment.center, children: [
      AnimatedBuilder(
        animation: _pulse,
        builder: (context, _) {
          final v = _pulse.value;
          return Container(
            width: 34 + 30 * v,
            height: 34 + 30 * v,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                  color: color.withOpacity((1 - v).clamp(0.0, 1.0)), width: 3),
            ),
          );
        },
      ),
      dot,
    ]);
  }

  // ───────── التنبيهات دبابيس ─────────

  List<Marker> _alertMarkers() {
    final byId = {for (final t in _all) t.id: t};
    final seen = <String>{};
    final out = <Marker>[];
    for (final a in _data.unreadAlerts) {
      final t = byId[a.treeId];
      if (t == null || !t.isVerifiedInventory || !seen.add(t.id)) continue;
      final c = a.severity == AlertSeverity.critical
          ? AppColors.critical
          : (a.severity == AlertSeverity.attention
          ? AppColors.attention
          : MapPalette.water);
      out.add(Marker(
        point: LatLng(t.lat, t.lon),
        width: 30,
        height: 40,
        alignment: Alignment.topCenter,
        child: Tooltip(
          message: '${a.title} · ${a.treeName}',
          child: GestureDetector(
            onTap: () {
              if (_drawing || _measuring || _placingTree) return;
              _select(t);
            },
            child: Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Icon(Icons.location_on_rounded,
                  size: 30,
                  color: c,
                  shadows: const [
                    Shadow(color: Colors.black54, blurRadius: 6)
                  ]),
            ),
          ),
        ),
      ));
    }
    return out;
  }

  // ───────── المسطرة ─────────

  void _toggleRuler() {
    setState(() {
      _measuring = !_measuring;
      _ruler.clear();
      if (_measuring) {
        _placingTree = false;
        _placingSensor = false;
      }
    });
  }

  List<Widget> _rulerLayers() {
    const amber = Color(0xFFFFC233);
    return [
      if (_ruler.length >= 3)
        PolygonLayer(polygons: [
          Polygon(
            points: List.of(_ruler),
            color: amber.withOpacity(.14),
            borderColor: Colors.transparent,
            borderStrokeWidth: 0,
          ),
        ]),
      if (_ruler.length >= 2)
        PolylineLayer(polylines: [
          Polyline(points: List.of(_ruler), color: amber, strokeWidth: 3),
        ]),
      CircleLayer(circles: [
        for (final p in _ruler)
          CircleMarker(
            point: p,
            radius: 6,
            useRadiusInMeter: false,
            color: Colors.white,
            borderColor: amber,
            borderStrokeWidth: 3,
          ),
      ]),
    ];
  }

  Widget _whiteCard({required Widget child}) => Positioned(
    left: 16,
    right: _cardRight,
    width: _cardWidth,
    bottom: _cardBottom,
    child: Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(.18), blurRadius: 18),
        ],
      ),
      child: child,
    ),
  );

  Widget _rulerPanel() {
    final pts = [for (final p in _ruler) CompoundPoint(p.latitude, p.longitude)];
    final length = pathLengthMeters(pts);
    final area = pts.length >= 3 ? CompoundModel.polygonAreaM2(pts) : null;
    return _whiteCard(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.straighten_rounded, color: AppColors.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                  _ruler.isEmpty
                      ? 'Tap points on the map to measure.'
                      : 'Distance: ${formatMeters(length)}',
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700)),
            ),
          ]),
          if (area != null)
            Padding(
              padding: const EdgeInsets.only(left: 34, top: 4),
              child: Text('Area: ${formatArea(area)}',
                  style: TextStyle(fontSize: 13, color: Colors.grey.shade700)),
            ),
          const SizedBox(height: 8),
          Row(children: [
            TextButton.icon(
              onPressed: _ruler.isEmpty
                  ? null
                  : () => setState(() => _ruler.removeLast()),
              icon: const Icon(Icons.undo_rounded, size: 18),
              label: const Text('Undo'),
            ),
            TextButton(
              onPressed:
              _ruler.isEmpty ? null : () => setState(() => _ruler.clear()),
              child: const Text('Clear'),
            ),
            const Spacer(),
            FilledButton(onPressed: _toggleRuler, child: const Text('Done')),
          ]),
        ],
      ),
    );
  }

  // ───────── إضافة شجرة (على الخريطة أو بالـ GPS) ─────────

  void _startPlacingTree() {
    if (!_data.requireEdit('add trees')) return;
    setState(() {
      _placingTree = true;
      _measuring = false;
      _placingSensor = false;
    });
  }

  Widget _treePlacePanel() {
    return _whiteCard(
      child: Row(children: [
        const Icon(Icons.park_rounded, color: AppColors.primary),
        const SizedBox(width: 10),
        const Expanded(
          child: Text('Tap the map at the tree trunk, or use GPS standing next to it.',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        ),
        TextButton.icon(
          onPressed: () {
            setState(() => _placingTree = false);
            _addTreeWithGps();
          },
          icon: const Icon(Icons.gps_fixed_rounded, size: 18),
          label: const Text('GPS'),
        ),
        TextButton(
            onPressed: () => setState(() => _placingTree = false),
            child: const Text('Cancel')),
      ]),
    );
  }

  Future<Position?> _gpsFix() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        _toast('Turn on location (GPS) first.');
        return null;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        _toast('Location permission is needed to place trees by GPS.');
        return null;
      }
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.best,
          timeLimit: Duration(seconds: 25),
        ),
      );
    } catch (e) {
      _toast('Could not get a GPS fix. Try again in the open.');
      debugPrint('GPS error: $e');
      return null;
    }
  }

  Future<void> _addTreeWithGps() async {
    if (!_data.requireEdit('add trees')) return;
    _toast('Getting GPS position…');
    final p = await _gpsFix();
    if (p == null || !mounted) return;
    final here = LatLng(p.latitude, p.longitude);
    setState(() => _myLocation = here);
    if (_mapReady) _mapController.move(here, math.max(_zoomNow, 18.0));
    await _askTreeDetails(here, accuracy: p.accuracy);
  }

  Future<void> _askTreeDetails(LatLng point, {double? accuracy}) async {
    var p = point;
    var acc = accuracy;
    var species = TreeSpecies.olive;
    var busy = false;
    final name = TextEditingController();
    final crown = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        final a = acc;
        final weak = a != null && a > 10;
        return AlertDialog(
          title: const Text('Add tree'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: name,
                  autofocus: true,
                  maxLength: 120,
                  decoration: const InputDecoration(
                      labelText: 'Name or tag (optional)',
                      hintText: 'e.g. Olive B-14'),
                ),
                DropdownButtonFormField<TreeSpecies>(
                  value: species,
                  decoration: const InputDecoration(labelText: 'Species'),
                  items: [
                    for (final s in TreeSpecies.values)
                      DropdownMenuItem(value: s, child: Text(s.label)),
                  ],
                  onChanged: (v) => setD(() => species = v ?? species),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: crown,
                  keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Crown diameter in metres (optional)',
                    hintText:
                    'Typical ${crownDiameterFor(species.label).toStringAsFixed(1)} m',
                  ),
                ),
                const SizedBox(height: 14),
                Row(children: [
                  Icon(a == null ? Icons.touch_app_rounded : Icons.gps_fixed_rounded,
                      size: 18, color: weak ? AppColors.attention : AppColors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${p.latitude.toStringAsFixed(6)}, ${p.longitude.toStringAsFixed(6)}\n'
                          '${a == null ? 'Placed on the map' : 'GPS accuracy ±${a.toStringAsFixed(1)} m'}',
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () async {
                      setD(() => busy = true);
                      final fix = await _gpsFix();
                      setD(() {
                        busy = false;
                        if (fix != null) {
                          p = LatLng(fix.latitude, fix.longitude);
                          acc = fix.accuracy;
                        }
                      });
                    },
                    child: Text(busy ? 'Locating…' : 'Use GPS'),
                  ),
                ]),
                if (weak)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                        'Low accuracy. Stand next to the trunk under open sky, wait a few seconds and press "Use GPS" again.',
                        style: TextStyle(fontSize: 12, color: AppColors.attention)),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: busy ? null : () => Navigator.pop(ctx, true),
                child: const Text('Save tree')),
          ],
        );
      }),
    );
    if (ok != true || !mounted) return;
    final id = 'T-${DateTime.now().millisecondsSinceEpoch.toRadixString(36).toUpperCase()}';
    final crownM = double.tryParse(crown.text.trim().replaceAll(',', '.'));
    final tree = TreeModel(
      id: id,
      name: name.text.trim().isEmpty ? '${species.label} $id' : name.text.trim(),
      species: species,
      zone: _zoneNameAt(p.latitude, p.longitude),
      status: TreeStatus.offline,
      soilMoisture: 0,
      temperature: 0,
      waterLevel: 0,
      humidity: 0,
      lastWatered: null,
      moistureHistory: const [],
      plantedAt: DateTime.now(),
      latitude: p.latitude,
      longitude: p.longitude,
      sensorOnline: false,
      source: acc == null ? 'map' : 'gps',
      gpsAccuracyM: acc,
      crownDiameterM: (crownM != null && crownM > 0 && crownM < 40) ? crownM : null,
    );
    _data.addTree(tree);
    _toast('Tree saved: ${tree.name}');
  }

  // ───────── استيراد CSV ─────────

  Future<void> _importCsv() async {
    if (!_data.requireEdit('import trees')) return;
    final ctrl = TextEditingController();
    CsvImportResult? res;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        final r = res;
        return AlertDialog(
          title: const Text('Import tree inventory (CSV)'),
          content: SizedBox(
            width: 600,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Paste the rows of your field survey (same columns as verified_tree_inventory_template.csv).\n'
                      'Needed: id, latitude, longitude. Optional: species, name, crown_m, gps_accuracy_m.\n'
                      'A tree with the same id gets its location updated; its sensor data is kept.',
                  style: TextStyle(fontSize: 12.5),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: ctrl,
                  minLines: 6,
                  maxLines: 12,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    hintText:
                    'id,latitude,longitude,species\nZP-001,30.044530,30.995990,Date Palm',
                  ),
                  onChanged: (_) => setD(() => res = parseTreeCsv(ctrl.text)),
                ),
                if (r != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    '${r.trees.length} trees ready'
                        '${r.skipped > 0 ? ' · ${r.skipped} duplicate rows skipped' : ''}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  for (final e in r.errors.take(5))
                    Text(e,
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.critical)),
                  if (r.errors.length > 5)
                    Text('+ ${r.errors.length - 5} more problems',
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.critical)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            FilledButton(
              onPressed: (r != null && r.trees.isNotEmpty)
                  ? () => Navigator.pop(ctx, true)
                  : null,
              child: Text('Import ${r?.trees.length ?? 0}'),
            ),
          ],
        );
      }),
    );
    final r = res;
    if (ok != true || r == null || !mounted) return;
    final existing = {for (final t in _data.trees) t.id: t};
    var added = 0, moved = 0;
    for (final t in r.trees) {
      final old = existing[t.id];
      if (old == null) {
        _data.addTree(t.copyWith(zone: _zoneNameAt(t.latitude, t.longitude)));
        added++;
      } else {
        // بنغيّر المكان والتاج بس، وقرايات السينسور زي ما هي
        _data.updateTree(old.copyWith(
          latitude: t.latitude,
          longitude: t.longitude,
          crownDiameterM: t.crownDiameterM,
          gpsAccuracyM: t.gpsAccuracyM,
          source: 'csv',
        ));
        moved++;
      }
    }
    _toast('Imported $added new trees'
        '${moved > 0 ? ', updated $moved locations' : ''}. '
        'Turn off "Demo trees" in Layers to see only the real inventory.');
  }

  // ───────── طبقة الصور عالية الدقة ─────────

  Future<void> _editImagery() async {
    if (!_data.requireEdit('change the imagery layer')) return;
    final url = TextEditingController(text: _imagery.url ?? '');
    final name = TextEditingController(text: _imagery.name);
    var maxZoom = _imagery.maxNativeZoom.toDouble().clamp(18.0, 23.0).toDouble();
    String? err;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        return AlertDialog(
          title: const Text('High-resolution imagery'),
          content: SizedBox(
            width: 520,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'XYZ tile link of your drone / orthophoto map (from WebODM, OpenDroneMap, QGIS or MapTiler). '
                      'It shows on top of the satellite for everyone in the company. Leave it empty to remove it.',
                  style: TextStyle(fontSize: 12.5),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: url,
                  decoration: InputDecoration(
                    labelText: 'Tile link',
                    hintText: 'https://tiles.example.com/farm/{z}/{x}/{y}.png',
                    errorText: err,
                  ),
                ),
                TextField(
                  controller: name,
                  decoration: const InputDecoration(
                      labelText: 'Name', hintText: 'Drone survey Nov 2026'),
                ),
                const SizedBox(height: 10),
                Text('Sharpest zoom of the imagery: ${maxZoom.round()}',
                    style: const TextStyle(fontSize: 12.5)),
                Slider(
                  value: maxZoom,
                  min: 18,
                  max: 23,
                  divisions: 5,
                  label: '${maxZoom.round()}',
                  onChanged: (v) => setD(() => maxZoom = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                final e = MapImagery.validate(url.text);
                if (e != null) {
                  setD(() => err = e);
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('Save'),
            ),
          ],
        );
      }),
    );
    if (ok != true || !mounted) return;
    await _imagery.save(
        newUrl: url.text, newName: name.text, maxZoom: maxZoom.round());
    if (mounted && _imagery.isSet) setState(() => _showImagery = true);
  }

  // ───────── شرايط الحالة: لايف + ري + طقس ─────────

  Widget _statusChips() {
    final last = _hub.lastReadingAt;
    final live = last != null &&
        DateTime.now().difference(last) < const Duration(minutes: 10);
    final active = _activeZones().length;
    final w = _weather;
    Widget chip(IconData i, Color c, String text) => GlassPanel(
      radius: 12,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(i, size: 14, color: c),
        const SizedBox(width: 6),
        Text(text,
            style: const TextStyle(
                fontSize: 12,
                color: MapPalette.text,
                fontWeight: FontWeight.w600)),
      ]),
    );
    return Wrap(spacing: 8, runSpacing: 8, children: [
      chip(
        Icons.circle,
        live ? MapPalette.accent : MapPalette.textFaint,
        last == null
            ? 'No sensor data yet'
            : '${live ? 'Live' : 'Offline'} · last reading ${_sinceLabel(last)}',
      ),
      if (active > 0)
        chip(Icons.water_drop_rounded, MapPalette.water,
            '$active zone${active == 1 ? '' : 's'} irrigating'),
      if (w != null)
        chip(
          _rainSoon ? Icons.umbrella_rounded : Icons.wb_sunny_outlined,
          _rainSoon ? MapPalette.attention : MapPalette.textMuted,
          '${w.maxTempC == null ? '' : '${w.maxTempC!.round()}° · '}'
              'rain ${w.precipitationProbability}%'
              '${_rainSoon ? ' · postpone irrigation' : ''}',
        ),
    ]);
  }

  Widget _speciesLegend() {
    final counts = <String, int>{};
    for (final t in _visible) {
      if (!t.isVerifiedInventory) continue;
      counts[t.species] = (counts[t.species] ?? 0) + 1;
    }
    final top = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Wrap(spacing: 16, runSpacing: 6, children: [
      for (final e in top.take(6))
        LegendDot(speciesColor(e.key), '${e.key} (${e.value})'),
    ]);
  }

  // ═══════════════════ المرحلة 2: المحابس، المواسير، الجدول، ET، إعادة التشغيل ═══════════════════

  bool get _hasEstimates => _travelValues != null
      ? _travelValues!.isNotEmpty
      : _hub.nodes.any((n) => n.isFresh);

  MoistureEstimate? _estimate(double lat, double lon) => _travelValues != null
      ? _ops.estimateFrom(_travelValues!, lat, lon)
      : _hub.estimateAt(lat, lon);

  /// null = لايف. غير كده = الوقت اللي الشريط واقف عليه.
  DateTime? get _travelAt => _replay && _replayHours > 0.01
      ? DateTime.now().subtract(Duration(minutes: (_replayHours * 60).round()))
      : null;

  static String _hhmm(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  String _inLabel(DateTime t) {
    final d = t.difference(DateTime.now());
    if (d.inMinutes < 60) return 'in ${math.max(1, d.inMinutes)} min';
    if (d.inHours < 24) {
      return 'in ${d.inHours}:${(d.inMinutes % 60).toString().padLeft(2, '0')}';
    }
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return '${days[t.weekday - 1]} ${_hhmm(t)}';
  }

  // ───────── طبقات الري على الخريطة ─────────

  static const Color _pipeColor = Color(0xFF5DCAA5);

  List<Widget> _valveLayers() {
    final openZones = {
      for (final z in _activeZones())
        if (z.value.status == IrrigationStatus.running) z.key.id
    };
    final byId = {for (final v in _ops.valves) v.id: v};
    return [
      PolylineLayer(polylines: [
        for (final p in _ops.pipes)
          if (p.points.length >= 2)
            Polyline(
              points: [for (final q in p.points) LatLng(q.lat, q.lon)],
              color: openZones.contains(byId[p.valveId]?.zoneId)
                  ? _irrigBlue
                  : _pipeColor,
              strokeWidth: 3.5,
            ),
        if (_drawingPipe && _pipeDraft.length >= 2)
          Polyline(
              points: List.of(_pipeDraft),
              color: const Color(0xFFFFC233),
              strokeWidth: 3.5),
      ]),
      IgnorePointer(
        ignoring: _toolActive,
        child: MarkerLayer(markers: [
          for (final v in _ops.valves)
            Marker(
              point: LatLng(v.lat, v.lon),
              width: 44,
              height: 44,
              child: GestureDetector(
                onTap: () => setState(() {
                  _selectedValve = v;
                  _whatIfMinutes = 15;
                  _selected = null;
                  _selectedNode = null;
                  _zone = null;
                }),
                child: Center(child: _valveDot(v)),
              ),
            ),
        ]),
      ),
    ];
  }

  Widget _valveDot(Valve v) {
    final e = _travelAt == null ? _ops.activeFor(v) : null;
    final running = e?.status == IrrigationStatus.running;
    final pending = e?.status == IrrigationStatus.pending;
    final c = running
        ? _irrigBlue
        : (pending ? AppColors.attention : const Color(0xFF5F5E5A));
    final sel = _selectedValve?.id == v.id;
    final dot = Container(
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: c,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: sel ? 4 : 2.5),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(.35), blurRadius: 6)
        ],
      ),
      child: const Icon(Icons.water_drop_rounded, size: 15, color: Colors.white),
    );
    if (!running) return Tooltip(message: v.name, child: dot);
    return Tooltip(
      message: v.name,
      child: Stack(alignment: Alignment.center, children: [
        AnimatedBuilder(
          animation: _pulse,
          builder: (context, _) => Container(
            width: 28 + 16 * _pulse.value,
            height: 28 + 16 * _pulse.value,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                  color: _irrigBlue.withOpacity(1 - _pulse.value), width: 2.5),
            ),
          ),
        ),
        dot,
      ]),
    );
  }

  Color _deficitColor(double r) => r > .5
      ? AppColors.critical
      : (r > .2 ? AppColors.attention : AppColors.healthy);

  /// ألوان احتياج المية + ليبل (محتاجة / خدت / الري الجاي) على كل منطقة.
  List<Widget> _waterNeedLayers() {
    if (!_showEt && !_showSchedule) return const [];
    final active = {for (final a in _activeZones()) a.key.id};
    final polys = <Polygon>[];
    final labels = <Marker>[];
    for (final z in _hub.zones) {
      final d = _demand[z.id];
      if (_showEt && d != null && d.needLiters > 0 && z.isPolygon &&
          !active.contains(z.id)) {
        final c = _deficitColor(d.deficitRatio);
        polys.add(Polygon(
          points: [for (final p in z.polygon) LatLng(p.lat, p.lon)],
          color: c.withOpacity(.26),
          borderColor: c,
          borderStrokeWidth: 2,
        ));
      }
      if (active.contains(z.id)) continue; // عليها ليبل "Irrigating" أصلاً
      final parts = <String>[z.name];
      if (_showEt && d != null && d.needLiters > 0) {
        parts.add(d.deficitLiters < 1
            ? 'need met'
            : 'short ${d.deficitLiters.round()} L');
      }
      final next = _showSchedule ? _ops.nextRunFor(z.id) : null;
      if (next != null) parts.add('next ${_inLabel(next)}');
      if (parts.length == 1) continue;
      labels.add(Marker(
        point: LatLng(z.latitude, z.longitude),
        width: 280,
        height: 32,
        child: Center(
          child: _mapLabel(
            icon: next != null && !_showEt
                ? Icons.schedule_rounded
                : Icons.opacity_rounded,
            color: d == null || !_showEt
                ? MapPalette.water
                : _deficitColor(d.deficitRatio),
            text: parts.join(' · '),
          ),
        ),
      ));
    }
    return [
      PolygonLayer(polygons: polys),
      IgnorePointer(child: MarkerLayer(markers: labels)),
    ];
  }

  // ───────── كارت المحبس + "لو رويت" ─────────

  Widget _valveCard(Valve v) {
    final zone = _ops.zoneOf(v);
    final e = _ops.activeFor(v);
    final running = e?.status == IrrigationStatus.running;
    final w = zone == null
        ? null
        : _ops.whatIf(zone, _whatIfMinutes,
        flowLpm: _ops.flowFor(v),
        canopyM2: _ops.canopyM2(zone, _demandTrees));
    final status = e == null
        ? 'Closed'
        : (running ? _eventLabel(e) : 'Opening…');
    Widget line(String a, String b) => Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(children: [
        Text(a, style: TextStyle(fontSize: 13, color: Colors.grey.shade700)),
        const Spacer(),
        Text(b,
            style:
            const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
      ]),
    );
    return _whiteCard(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.water_drop_rounded, color: _irrigBlue),
            const SizedBox(width: 8),
            Expanded(
              child: Text('${v.name} · ${zone?.name ?? 'no zone'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700)),
            ),
            Text(status,
                style: TextStyle(
                    fontSize: 12,
                    color: e == null ? Colors.grey.shade700 : _irrigBlue,
                    fontWeight: FontWeight.w700)),
            IconButton(
              tooltip: 'Close',
              icon: const Icon(Icons.close_rounded, size: 20),
              onPressed: () => setState(() => _selectedValve = null),
            ),
          ]),
          if (e == null && w != null) ...[
            Row(children: [
              Text('If you irrigate for $_whatIfMinutes min',
                  style: TextStyle(fontSize: 13, color: Colors.grey.shade700)),
              Expanded(
                child: Slider(
                  value: _whatIfMinutes.toDouble(),
                  min: 5,
                  max: IrrigationHub.maxMinutes.toDouble(),
                  divisions: (IrrigationHub.maxMinutes - 5) ~/ 5,
                  onChanged: (x) => setState(() => _whatIfMinutes = x.round()),
                ),
              ),
            ]),
            line(
                'Moisture',
                w.before == null
                    ? 'no sensor data here'
                    : '${w.before!.round()}% → ${w.after!.round()}%'),
            line('Water', '${w.liters.round()} L'),
            if (w.drainedLiters > 1)
              line('Drains below the roots', '~${w.drainedLiters.round()} L'),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                w.basedOnIrrigations > 0
                    ? 'Based on the last ${w.basedOnIrrigations} irrigations of this zone.'
                    : 'Estimated from the soil volume under the trees.',
                style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(children: [
            if (e == null)
              FilledButton.icon(
                onPressed: zone == null
                    ? null
                    : () => _ops.openValve(v, _whatIfMinutes),
                icon: const Icon(Icons.play_arrow_rounded, size: 18),
                label: const Text('Open valve'),
              )
            else
              FilledButton.icon(
                style: FilledButton.styleFrom(
                    backgroundColor: AppColors.critical),
                onPressed: () => _ops.closeValve(v),
                icon: const Icon(Icons.stop_rounded, size: 18),
                label: const Text('Close valve'),
              ),
            const Spacer(),
            if (_data.canEdit) ...[
              TextButton.icon(
                onPressed: () => setState(() {
                  _drawingPipe = true;
                  _pipeValve = v;
                  _pipeDraft
                    ..clear()
                    ..add(LatLng(v.lat, v.lon));
                  _selectedValve = null;
                }),
                icon: const Icon(Icons.timeline_rounded, size: 18),
                label: const Text('Draw pipe'),
              ),
              IconButton(
                tooltip: 'Delete valve',
                icon: const Icon(Icons.delete_outline_rounded),
                onPressed: () async {
                  final ok = await _confirm('Delete ${v.name}?',
                      'Its pipes are deleted too.');
                  if (ok) {
                    await _ops.deleteValve(v.id);
                    if (mounted) setState(() => _selectedValve = null);
                  }
                },
              ),
            ],
          ]),
        ],
      ),
    );
  }

  /// المحبس والجدول لازم يبقوا على منطقة ري. لو مفيش مناطق، بنعرض نعملها
  /// هنا على طول بدل ما نقول "ارسم منطقة الأول" ونوقف.
  Future<bool> _ensureZones() async {
    if (_hub.zones.isNotEmpty) return true;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('No irrigation zones yet'),
        content: const Text(
            'Valves and schedules belong to an irrigation zone. '
                'Create the 4 pilot zones now (North Grove, Central Lawn, '
                'South Garden, Entrance Avenue), or draw your own zone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          OutlinedButton(
              onPressed: () => Navigator.pop(ctx, 'draw'),
              child: const Text('Draw a zone')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, 'pilot'),
              child: const Text('Create 4 pilot zones')),
        ],
      ),
    );
    if (!mounted) return false;
    if (choice == 'draw') {
      setState(() => _irrigationOpen = false);
      Navigator.of(context).popUntil((r) => r.isFirst);
      _startDrawing(DrawKind.zone);
      return false;
    }
    if (choice != 'pilot') return false;
    await _hub.addZones(List.of(kMadinatyZones));
    if (!mounted) return false;
    setState(() {
      _showZones = true;
      _showEt = true;
    });
    _toast('4 zones created in the pilot area.');
    return _hub.zones.isNotEmpty;
  }

  Future<bool> _confirm(String title, String body) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Confirm')),
        ],
      ),
    );
    return ok == true;
  }

  // ───────── إضافة محبس / رسم ماسورة ─────────

  Future<void> _startPlacingValve() async {
    if (!_data.requireEdit('add valves')) return;
    if (!await _ensureZones()) return;
    if (!mounted) return;
    setState(() {
      _placingValve = true;
      _measuring = false;
      _placingTree = false;
      _placingSensor = false;
      _selectedValve = null;
    });
  }

  Future<void> _askValveDetails(LatLng p) async {
    final zone = _ops.zoneAt(p.latitude, p.longitude);
    if (zone == null) {
      _toast('Put the valve inside an irrigation zone.');
      return;
    }
    final name = TextEditingController(
        text: 'Valve ${_ops.valves.length + 1}');
    final flow = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('New valve in ${zone.name}'),
        content: SizedBox(
          width: 380,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: name,
                autofocus: true,
                maxLength: 60,
                decoration: const InputDecoration(labelText: 'Name')),
            TextField(
              controller: flow,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Flow in litres per minute (optional)',
                hintText:
                'Default ${_hub.flowLitersPerMinute.round()} L/min from settings',
              ),
            ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Add valve')),
        ],
      ),
    );
    if (ok != true) return;
    final f = double.tryParse(flow.text.trim().replaceAll(',', '.'));
    final saved = await _ops.addValve(Valve(
      id: '',
      name: name.text.trim().isEmpty ? 'Valve' : name.text.trim(),
      lat: p.latitude,
      lon: p.longitude,
      zoneId: zone.id,
      flowLpm: (f != null && f > 0 && f <= 1000) ? f : null,
    ));
    if (saved) _toast('Valve added. Open it, or draw its pipe.');
  }

  Widget _pipePanel() => _whiteCard(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          const Icon(Icons.timeline_rounded, color: _pipeColor),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Pipe from ${_pipeValve?.name ?? 'valve'}: tap along its route '
                  '(${formatMeters(pathLengthMeters([for (final p in _pipeDraft) CompoundPoint(p.latitude, p.longitude)]))}).',
              style: const TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          TextButton.icon(
            onPressed: _pipeDraft.length <= 1
                ? null
                : () => setState(() => _pipeDraft.removeLast()),
            icon: const Icon(Icons.undo_rounded, size: 18),
            label: const Text('Undo'),
          ),
          TextButton(
            onPressed: () => setState(() {
              _drawingPipe = false;
              _pipeDraft.clear();
            }),
            child: const Text('Cancel'),
          ),
          const Spacer(),
          FilledButton(
            onPressed: _pipeDraft.length < 2
                ? null
                : () async {
              final v = _pipeValve;
              if (v == null) return;
              final ok = await _ops.addPipe(v.id, [
                for (final p in _pipeDraft)
                  CompoundPoint(p.latitude, p.longitude)
              ]);
              if (!mounted) return;
              setState(() {
                _drawingPipe = false;
                _pipeDraft.clear();
              });
              if (ok) _toast('Pipe saved.');
            },
            child: const Text('Save pipe'),
          ),
        ]),
      ],
    ),
  );

  Widget _valvePlacePanel() => _whiteCard(
    child: Row(children: [
      const Icon(Icons.water_drop_rounded, color: _irrigBlue),
      const SizedBox(width: 10),
      const Expanded(
        child: Text('Tap the map where the valve is (inside a zone).',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
      ),
      TextButton(
          onPressed: () => setState(() => _placingValve = false),
          child: const Text('Cancel')),
    ]),
  );

  // ───────── زرار الطوارئ ─────────

  Future<void> _stopAll() async {
    final n = _hub.events.where((e) => e.isActive).length;
    if (n == 0) {
      _toast('Nothing is irrigating right now.');
      return;
    }
    final ok = await _confirm('Stop all irrigation?',
        'Cancels $n running or waiting irrigation order${n == 1 ? '' : 's'} in every zone.');
    if (!ok) return;
    final stopped = await _ops.stopAll();
    if (stopped > 0) _toast('Stopped $stopped irrigation order${stopped == 1 ? '' : 's'}.');
  }

  // ───────── جدول الري ─────────

  Future<void> _openSchedules() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AnimatedBuilder(
        animation: _ops,
        builder: (ctx, _) => AlertDialog(
          title: const Text('Irrigation schedule'),
          content: SizedBox(
            width: 480,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Runs on the manager\'s device and on the server. '
                      'Smart: ET today ${_ops.et0Mm.toStringAsFixed(1)} mm'
                      '${_ops.et0IsMeasured ? '' : ' (monthly average)'}, '
                      'so durations are ×${_ops.etFactor.toStringAsFixed(2)}; skipped if rain is expected.',
                  style: const TextStyle(fontSize: 12.5),
                ),
                const SizedBox(height: 10),
                if (_ops.schedules.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('No schedules yet.'),
                  ),
                for (final s in _ops.schedules)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                        s.enabled
                            ? Icons.schedule_rounded
                            : Icons.pause_circle_outline_rounded,
                        color: s.enabled ? AppColors.primary : Colors.grey),
                    title: Text(
                        '${s.zoneName} · ${s.times.join(', ')} · ${s.durationMinutes} min'),
                    subtitle: Text([
                      _daysLabel(s.days),
                      if (s.smartEt) 'smart',
                      if (s.nextRun(DateTime.now()) != null)
                        'next ${_inLabel(s.nextRun(DateTime.now())!)}',
                      if (_ops.lastSkip[s.id] != null)
                        'last skipped: ${_ops.lastSkip[s.id]}',
                    ].join(' · ')),
                    trailing: _data.canEdit
                        ? Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () => _editSchedule(s)),
                      IconButton(
                          icon: const Icon(Icons.delete_outline_rounded),
                          onPressed: () => _ops.deleteSchedule(s.id)),
                    ])
                        : null,
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close')),
            if (_data.canEdit)
              FilledButton.icon(
                onPressed: () => _editSchedule(null),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('New schedule'),
              ),
          ],
        ),
      ),
    );
  }

  static String _daysLabel(List<int> days) {
    if (days.length == 7) return 'every day';
    const n = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final s = [...days]..sort();
    return s.map((d) => n[d - 1]).join(' ');
  }

  Future<void> _editSchedule(IrrigationSchedule? old) async {
    if (!_data.requireEdit('change the irrigation schedule')) return;
    if (!await _ensureZones()) return;
    var zoneId = old?.zoneId ?? _hub.zones.first.id;
    if (!_hub.zones.any((z) => z.id == zoneId)) zoneId = _hub.zones.first.id;
    final times = TextEditingController(text: old?.times.join(', ') ?? '06:00');
    final days = <int>{...?old?.days};
    if (old == null) days.addAll([1, 2, 3, 4, 5, 6, 7]);
    var minutes = (old?.durationMinutes ?? 15).toDouble();
    var smart = old?.smartEt ?? true;
    var enabled = old?.enabled ?? true;
    String? err;
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
        return AlertDialog(
          title: Text(old == null ? 'New schedule' : 'Edit schedule'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<String>(
                  value: zoneId,
                  decoration: const InputDecoration(labelText: 'Zone'),
                  items: [
                    for (final z in _hub.zones)
                      DropdownMenuItem(value: z.id, child: Text(z.name)),
                  ],
                  onChanged: (v) => setD(() => zoneId = v ?? zoneId),
                ),
                TextField(
                  controller: times,
                  decoration: InputDecoration(
                    labelText: 'Times (24h, comma separated)',
                    hintText: '06:00, 18:30',
                    errorText: err,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (var i = 1; i <= 7; i++)
                    FilterChip(
                      label: Text(names[i - 1]),
                      selected: days.contains(i),
                      onSelected: (on) => setD(() {
                        if (on) {
                          days.add(i);
                        } else {
                          days.remove(i);
                        }
                      }),
                    ),
                ]),
                const SizedBox(height: 10),
                Text('Duration: ${minutes.round()} min'),
                Slider(
                  value: minutes,
                  min: 1,
                  max: IrrigationHub.maxMinutes.toDouble(),
                  divisions: IrrigationHub.maxMinutes - 1,
                  onChanged: (v) => setD(() => minutes = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Smart (weather and ET)'),
                  subtitle: const Text(
                      'Longer on hot days, shorter on cool days, skipped if rain is expected or the soil is already wet.'),
                  value: smart,
                  onChanged: (v) => setD(() => smart = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Enabled'),
                  value: enabled,
                  onChanged: (v) => setD(() => enabled = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                final list = times.text
                    .split(RegExp(r'[,\s]+'))
                    .where((t) => t.isNotEmpty)
                    .toList();
                final bad = list
                    .where((t) => IrrigationSchedule.parseTime(t) == null)
                    .toList();
                if (list.isEmpty || bad.isNotEmpty || list.length > 12) {
                  setD(() => err = list.isEmpty
                      ? 'Add at least one time.'
                      : (bad.isNotEmpty
                      ? '"${bad.first}" is not a time like 06:30.'
                      : 'At most 12 times a day.'));
                  return;
                }
                if (days.isEmpty) {
                  setD(() => err = 'Pick at least one day.');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('Save'),
            ),
          ],
        );
      }),
    );
    if (ok != true) return;
    final zone = _hub.zones.firstWhere((z) => z.id == zoneId);
    final list = times.text
        .split(RegExp(r'[,\s]+'))
        .where((t) => t.isNotEmpty)
        .map((t) {
      final p = IrrigationSchedule.parseTime(t)!;
      return '${p.h.toString().padLeft(2, '0')}:${p.m.toString().padLeft(2, '0')}';
    }).toList()
      ..sort();
    await _ops.saveSchedule(IrrigationSchedule(
      id: old?.id ?? '',
      zoneId: zone.id,
      zoneName: zone.name,
      times: list,
      days: days.toList()..sort(),
      durationMinutes: minutes.round(),
      enabled: enabled,
      smartEt: smart,
    ));
  }

  // ───────── شريط الـ 24 ساعة ─────────

  void _togglePlay() {
    if (_playTimer != null) {
      _playTimer?.cancel();
      setState(() => _playTimer = null);
      return;
    }
    if (_replayHours < 0.3) _replayHours = 24;
    _playTimer = Timer.periodic(const Duration(milliseconds: 350), (_) {
      if (!mounted) return;
      _replayHours = math.max(0, _replayHours - 0.25);
      if (_replayHours <= 0) {
        _playTimer?.cancel();
        _playTimer = null;
      }
      _refresh();
    });
    setState(() {});
  }

  Widget _replayBar() {
    final now = DateTime.now();
    final at = _travelAt;
    final marks = _ops.irrigationMarks(now.subtract(const Duration(hours: 24)), now);
    final label = at == null
        ? 'Live'
        : '${at.day == now.day ? 'Today' : 'Yesterday'} ${_hhmm(at)}';
    return GlassPanel(
      radius: 14,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: Row(children: [
        IconButton(
          tooltip: _playTimer == null ? 'Play the last 24 hours' : 'Pause',
          icon: Icon(
              _playTimer == null
                  ? Icons.play_arrow_rounded
                  : Icons.pause_rounded,
              color: MapPalette.text),
          onPressed: _togglePlay,
        ),
        SizedBox(
          width: 118,
          child: Text(label,
              style: const TextStyle(
                  color: MapPalette.text,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700)),
        ),
        Expanded(
          child: LayoutBuilder(builder: (context, box) {
            // يمين = دلوقتي، شمال = من 24 ساعة
            return Stack(alignment: Alignment.center, children: [
              for (final m in marks)
                Positioned(
                  left: 24 +
                      (box.maxWidth - 48) *
                          (1 - now.difference(m).inMinutes / (24 * 60)),
                  top: 6,
                  child: Container(
                      width: 3, height: 10, color: const Color(0xFF85B7EB)),
                ),
              Slider(
                value: (24 - _replayHours).clamp(0.0, 24.0).toDouble(),
                min: 0,
                max: 24,
                divisions: 96,
                onChanged: (v) {
                  _playTimer?.cancel();
                  _playTimer = null;
                  _replayHours = 24 - v;
                  _refresh();
                },
              ),
            ]);
          }),
        ),
        TextButton(
          onPressed: at == null
              ? null
              : () {
            _playTimer?.cancel();
            _playTimer = null;
            _replayHours = 0;
            _refresh();
          },
          child: const Text('Live'),
        ),
        IconButton(
          tooltip: 'Close replay',
          icon: const Icon(Icons.close_rounded, color: MapPalette.textMuted),
          onPressed: () {
            _playTimer?.cancel();
            _playTimer = null;
            _replay = false;
            _replayHours = 0;
            _refresh();
          },
        ),
      ]),
    );
  }

  /// كل حاجات الري بتشتغل على "مناطق ري". الداتا المشتركة الجديدة بتبدأ فاضية،
  /// فبنقول ده بوضوح ونديله طريقتين يعمل بيهم مناطق.
  Widget _noZonesHint() => Container(
    margin: const EdgeInsets.only(bottom: 8, right: 8),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: MapPalette.attention.withOpacity(.14),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: MapPalette.attention.withOpacity(.5)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('No irrigation zones yet',
            style: TextStyle(
                color: MapPalette.text, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        const Text(
            'Valves, schedules, water need and the blue "irrigating" '
                'colour all work per zone. Create zones first.',
            style: TextStyle(color: MapPalette.textMuted, fontSize: 12)),
        if (_data.canEdit) ...[
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            FilledButton.icon(
              onPressed: () async {
                await _hub.addZones(List.of(kMadinatyZones));
                if (!mounted) return;
                setState(() {
                  _showZones = true;
                  _showEt = true;
                });
                _toast('4 zones created in the pilot area.');
              },
              icon: const Icon(Icons.grid_view_rounded, size: 16),
              label: const Text('Create 4 pilot zones'),
            ),
            OutlinedButton.icon(
              onPressed: () {
                setState(() => _irrigationOpen = false);
                _startDrawing(DrawKind.zone);
              },
              icon: const Icon(Icons.draw_rounded, size: 16),
              label: const Text('Draw a zone'),
            ),
          ]),
        ],
      ],
    ),
  );

  /// الجزء الجديد في قايمة الطبقات.
  List<Widget> _irrigationMenuItems() => [
    const Divider(color: MapPalette.stroke, height: 14),
    const Padding(
      padding: EdgeInsets.only(bottom: 4),
      child: Text('Irrigation',
          style: TextStyle(
              color: MapPalette.accent,
              fontSize: 12,
              fontWeight: FontWeight.w700)),
    ),
    if (_hub.zones.isEmpty) _noZonesHint(),
    _darkSwitch(Icons.water_drop_outlined, 'Valves and pipes', _showValves,
            (v) => setState(() => _showValves = v),
        note: '${_ops.valves.length} valves · ${_ops.pipes.length} pipes'),
    _darkSwitch(Icons.schedule_rounded, 'Schedule', _showSchedule,
            (v) => setState(() => _showSchedule = v),
        note: '${_ops.schedules.where((s) => s.enabled).length} active schedules'),
    _darkSwitch(Icons.wb_sunny_outlined, 'Water need (ET)', _showEt,
            (v) => setState(() => _showEt = v),
        note:
        'ET today ${_ops.et0Mm.toStringAsFixed(1)} mm${_ops.et0IsMeasured ? '' : ' (avg)'}'),
    _darkSwitch(Icons.history_rounded, '24-hour replay', _replay, (v) {
      _replay = v;
      if (!v) {
        _playTimer?.cancel();
        _playTimer = null;
        _replayHours = 0;
      }
      _refresh();
    }),
    const SizedBox(height: 6),
    Wrap(spacing: 6, runSpacing: 6, children: [
      if (_data.canEdit)
        OutlinedButton.icon(
          onPressed: _startPlacingValve,
          icon: const Icon(Icons.add_rounded, size: 16),
          label: const Text('Add valve'),
        ),
      OutlinedButton.icon(
        onPressed: _openSchedules,
        icon: const Icon(Icons.schedule_rounded, size: 16),
        label: const Text('Schedules'),
      ),
      if (_data.canEdit)
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: AppColors.critical),
          onPressed: _stopAll,
          icon: const Icon(Icons.stop_circle_outlined, size: 16),
          label: const Text('Stop all valves'),
        ),
    ]),
  ];

  // ───────────────────────── سينسورات ومناطق ري ─────────────────────────

  void _selectNode(SensorNode n) {
    _selectedNode = n;
    _zone = null;
    _selected = null;
    _rebuildLayers();
    if (_mapReady) _mapController.move(LatLng(n.lat, n.lon), 18);
  }

  void _selectZone(CompoundModel z) {
    _zone = z;
    _selectedNode = null;
    _selected = null;
    _rebuildLayers();
    _fitCompound(z);
  }

  void _startPlacingSensor() {
    setState(() {
      _placingSensor = true;
      _drawing = false;
      _draft.clear();
      _selected = null;
      _selectedNode = null;
      _zone = null;
    });
  }

  Future<void> _askSensorName(LatLng p) async {
    final ctrl = TextEditingController(text: 'Sensor ${_hub.nodes.length + 1}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New sensor'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: ctrl,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Sensor name'),
            ),
            const SizedBox(height: 12),
            Text(
                '${p.latitude.toStringAsFixed(6)}, ${p.longitude.toStringAsFixed(6)}',
                style:
                const TextStyle(fontSize: 12, color: AppColors.textGrey)),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save')),
        ],
      ),
    );
    final name = ctrl.text.trim();
    ctrl.dispose();
    if (ok != true || name.isEmpty) return;

    final id = 'node_${DateTime.now().millisecondsSinceEpoch}';
    _hub.addNode(SensorNode(id: id, name: name, lat: p.latitude, lon: p.longitude));
    _toast('Sensor created. Put this ID in the ESP32 code: $id');
    _selectNode(_hub.nodes.firstWhere((n) => n.id == id));
  }

  Future<void> _splitIntoZones() async {
    final base =
        _compound ?? (_data.compounds.isEmpty ? null : _data.compounds.first);
    if (base == null) {
      _toast('Create a compound first.');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Split into zones'),
        content: Text('Create 4 irrigation zones (2 × 2) inside "${base.name}"?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Create')),
        ],
      ),
    );
    if (ok != true) return;
    final created = _hub.splitIntoZones(base, 2, 2);
    if (created.isEmpty) {
      _toast('Could not split this area.');
      return;
    }
    await _hub.addZones(created);
    _toast('Created ${created.length} zones.');
  }

  void _openLayers() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Map layers',
                      style:
                      TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Trees'),
                    value: _showTrees,
                    onChanged: (v) {
                      _showTrees = v;
                      setSheet(() {});
                      _rebuildLayers();
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Tree pins'),
                    subtitle: const Text(
                        'Off = grouped into numbered circles when zoomed out'),
                    value: _treesAsNodes,
                    onChanged: (v) {
                      _treesAsNodes = v;
                      setSheet(() {});
                      _rebuildLayers();
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Compounds'),
                    subtitle: const Text('Compound boundaries'),
                    value: _showCompounds,
                    onChanged: (v) {
                      setSheet(() {});
                      setState(() => _showCompounds = v);
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Tree density'),
                    subtitle: const Text('Heat layer: where trees are concentrated'),
                    value: _showDensity,
                    onChanged: (v) {
                      _showDensity = v;
                      setSheet(() {});
                      _rebuildLayers();
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Sensors'),
                    subtitle: const Text('Installed sensors and their latest reading'),
                    value: _showSensors,
                    onChanged: (v) {
                      setSheet(() {});
                      setState(() => _showSensors = v);
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Irrigation zones'),
                    subtitle: const Text('Areas watered by one valve'),
                    value: _showZones,
                    onChanged: (v) {
                      setSheet(() {});
                      setState(() => _showZones = v);
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Soil moisture (estimated)'),
                    subtitle: const Text('Interpolated from sensors, within 300 m only'),
                    value: _showMoisture,
                    onChanged: (v) {
                      _showMoisture = v;
                      setSheet(() {});
                      _rebuildLayers();
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(_imagery.isSet ? _imagery.name : 'High-res imagery'),
                    subtitle: Text(_imagery.isSet
                        ? 'Drone / orthophoto on top of the satellite'
                        : 'No imagery link yet'),
                    value: _showImagery && _imagery.isSet,
                    onChanged: _imagery.isSet
                        ? (v) {
                      setSheet(() {});
                      setState(() => _showImagery = v);
                    }
                        : null,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Sensor coverage (300 m)'),
                    subtitle: const Text('Where moisture can be estimated'),
                    value: _showCoverage,
                    onChanged: (v) {
                      setSheet(() {});
                      setState(() => _showCoverage = v);
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Alerts on map'),
                    value: _showAlerts,
                    onChanged: (v) {
                      setSheet(() {});
                      setState(() => _showAlerts = v);
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Colour by species'),
                    value: _colorBySpecies,
                    onChanged: (v) {
                      _colorBySpecies = v;
                      setSheet(() {});
                      _rebuildLayers();
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Demo trees'),
                    subtitle: const Text('Off = only the real inventory'),
                    value: gShowDemoInventory,
                    onChanged: (v) {
                      gShowDemoInventory = v;
                      setSheet(() {});
                      _refresh();
                    },
                  ),
                  const Divider(),
                  const Text('Irrigation',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Valves and pipes'),
                    value: _showValves,
                    onChanged: (v) {
                      setSheet(() {});
                      setState(() => _showValves = v);
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Schedule'),
                    value: _showSchedule,
                    onChanged: (v) {
                      setSheet(() {});
                      setState(() => _showSchedule = v);
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Water need (ET)'),
                    subtitle: Text(
                        'ET today ${_ops.et0Mm.toStringAsFixed(1)} mm'),
                    value: _showEt,
                    onChanged: (v) {
                      setSheet(() {});
                      setState(() => _showEt = v);
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('24-hour replay'),
                    value: _replay,
                    onChanged: (v) {
                      setSheet(() {});
                      _replay = v;
                      if (!v) {
                        _playTimer?.cancel();
                        _playTimer = null;
                        _replayHours = 0;
                      }
                      _refresh();
                    },
                  ),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    if (_data.canEdit)
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _startPlacingValve();
                        },
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Add valve'),
                      ),
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _openSchedules();
                      },
                      icon: const Icon(Icons.schedule_rounded, size: 18),
                      label: const Text('Schedules'),
                    ),
                    if (_data.canEdit)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                            backgroundColor: AppColors.critical),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _stopAll();
                        },
                        icon: const Icon(Icons.stop_circle_outlined, size: 18),
                        label: const Text('Stop all'),
                      ),
                  ]),
                  const Divider(),
                  if (_data.canEdit)
                    Wrap(spacing: 8, children: [
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _importCsv();
                        },
                        icon: const Icon(Icons.upload_file_rounded, size: 18),
                        label: const Text('Import CSV'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _editImagery();
                        },
                        icon: const Icon(Icons.link_rounded, size: 18),
                        label: const Text('Imagery link'),
                      ),
                    ]),
                  const Divider(),
                  const SizedBox(height: 4),
                  const Text('Basemap',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  SegmentedButton<Basemap>(
                    segments: const [
                      ButtonSegment(
                          value: Basemap.street,
                          label: Text('Street'),
                          icon: Icon(Icons.map_outlined)),
                      ButtonSegment(
                          value: Basemap.satellite,
                          label: Text('Satellite'),
                          icon: Icon(Icons.satellite_alt_outlined)),
                    ],
                    selected: {_basemap},
                    onSelectionChanged: (s) {
                      setSheet(() {});
                      setState(() => _basemap = s.first);
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ───────────────────────── UI ─────────────────────────

  /// بيتحدد في build حسب عرض مساحة الخريطة.
  bool _desktopLayout = false;
  double? get _cardRight => _desktopLayout ? null : 16;
  double? get _cardWidth => _desktopLayout ? 430 : null;
  double get _cardBottom => _desktopLayout ? 84 : 20;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      _desktopLayout = c.maxWidth >= 900;
      return _desktopLayout ? _buildDesktop() : _buildMobile(context);
    });
  }

  Widget _buildMobile(BuildContext context) {
    final showResults =
        _searchFocus.hasFocus && _query.trim().isNotEmpty && _visible.isNotEmpty;
    final comp = _compound;

    // الكارت اللي تحت: الرسم > الشجرة > إحصائيات الكمبوند
    SensorNode? node;
    final sn = _selectedNode;
    if (sn != null) {
      for (final x in _hub.nodes) {
        if (x.id == sn.id) node = x;
      }
    }
    final zone = _zone;

    double bottomInset = 24;
    if (_toolActive || _selectedValve != null) {
      bottomInset = _selectedValve != null ? 300 : 170;
    } else if (_selected != null) {
      bottomInset = 300;
    } else if (node != null) {
      bottomInset = 280;
    } else if (zone != null) {
      bottomInset = 380;
    } else if (comp != null) {
      bottomInset = 190;
    }

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Stack(
        children: [
          _flutterMap(),

          // Search + compound + filters
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _searchBar(),
                    if (showResults) _resultsList(),
                    const SizedBox(height: 10),
                    _compoundBar(),
                    const SizedBox(height: 8),
                    _filterChips(),
                    const SizedBox(height: 8),
                    _countPill(),
                    const SizedBox(height: 8),
                    _statusChips(),
                  ],
                ),
              ),
            ),
          ),

          // أدوات GIS
          Positioned(
            right: 16,
            bottom: bottomInset,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _tool(Icons.layers_outlined, 'Layers', _openLayers),
                const SizedBox(height: 10),
                if (_data.canEdit) ...[
                  _tool(Icons.add_location_alt_outlined,
                      'Add tree here (GPS)', _addTreeWithGps),
                  const SizedBox(height: 10),
                ],
                _tool(Icons.straighten_rounded, 'Measure', _toggleRuler),
                const SizedBox(height: 10),
                _tool(Icons.sensors_rounded, 'Add sensor', _startPlacingSensor),
                const SizedBox(height: 10),
                _tool(Icons.water_drop_outlined, 'Nearest tree needing water',
                    _nearestThirsty),
                const SizedBox(height: 10),
                _tool(Icons.ios_share_rounded, 'Copy GeoJSON', _copyGeoJson),
                const SizedBox(height: 10),
                _tool(Icons.my_location_rounded, 'My location', _goToMyLocation),
              ],
            ),
          ),

          if (_loading) const Center(child: CircularProgressIndicator()),
          if (_error != null) _errorBanner(_error!),
          if (_showMoisture) _moistureLegend(bottomInset),
          if (_replay)
            Positioned(
              left: 12,
              right: 12,
              bottom: bottomInset + 64,
              child: _replayBar(),
            ),
          if (_drawingPipe)
            _pipePanel()
          else if (_placingValve)
            _valvePlacePanel()
          else if (_selectedValve != null)
              _valveCard(_selectedValve!)
            else if (_measuring)
                _rulerPanel()
              else if (_placingTree)
                  _treePlacePanel()
                else if (_placingSensor)
                    _placePanel()
                  else if (_drawing)
                      _drawPanel()
                    else if (_selected != null)
                        _detailsCard(_selected!)
                      else if (node != null)
                          _sensorCard(node)
                        else if (zone != null)
                            _zoneCard(zone)
                          else if (comp != null)
                              _compoundStatsCard(comp),
        ],
      ),
    );
  }

  /// ضغطة على الخريطة (من flutter_map أو من الطبقة الشفافة وقت الأدوات).
  void _handleMapTap(LatLng point) {
    if (_placingValve) {
      setState(() => _placingValve = false);
      _askValveDetails(point);
      return;
    }
    if (_drawingPipe) {
      setState(() => _pipeDraft.add(point));
      return;
    }
    if (_measuring) {
      setState(() => _ruler.add(point));
      return;
    }
    if (_placingTree) {
      setState(() => _placingTree = false);
      _askTreeDetails(point);
      return;
    }
    if (_placingSensor) {
      setState(() => _placingSensor = false);
      _askSensorName(point);
      return;
    }
    if (_drawing) {
      setState(() => _draft.add(point));
      return;
    }
    _searchFocus.unfocus();
    _selectedNode = null;
    _zone = null;
    _selectedValve = null;
    _select(null);
  }

  /// وقت المسطرة / إضافة شجرة / سينسور / رسم: طبقة شفافة فوق الخريطة بتلقط
  /// الضغطة نفسها. طبقات الرطوبة والكثافة والكمبوند بتمسك الضغطة في
  /// flutter_map فـ onTap ساعات ما بيوصلش. السحب والزوم بيعدّوا عادي.
  Widget _toolTapCatcher() => MouseRegion(
    cursor: SystemMouseCursors.precise,
    child: GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTapUp: (d) {
        if (!_mapReady) return;
        _handleMapTap(_mapController.camera.offsetToCrs(d.localPosition));
      },
    ),
  );

  Widget _flutterMap() => Stack(children: [
    Positioned.fill(child: _flutterMapCore()),
    if (_toolActive) Positioned.fill(child: _toolTapCatcher()),
  ]);

  Widget _flutterMapCore() {
    final isStreet = _basemap == Basemap.street;
    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(
        initialCenter: _defaultLocation,
        initialZoom: 15,
        minZoom: 3,
        maxZoom: _maxZoom,
        onMapReady: () {
          _mapReady = true;
          _camera = _mapController.camera;
          _refresh();
        },
        onPositionChanged: (camera, hasGesture) {
          _camera = camera;
          _debounce?.cancel();
          _debounce = Timer(const Duration(milliseconds: 150), () {
            if (mounted) _rebuildLayers();
          });
        },
        onTap: (_, point) {
          if (_toolActive) return; // الطبقة الشفافة هي اللي بتلقطها
          _handleMapTap(point);
        },
      ),
      children: [
        TileLayer(
          key: ValueKey(_basemap),
          urlTemplate: isStreet
          // Esri Street (نفس مزوّد الساتلايت): tile.openstreetmap.org بيرفض
          // طلبات كتير من تطبيقات الويب وبيطلع رمادي.
              ? 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Street_Map/MapServer/tile/{z}/{y}/{x}'
              : 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
          userAgentPackageName: 'com.example.finalpro1',
          maxNativeZoom: isStreet ? 19 : 18,
        ),
        // صور درون / أورثوفوتو فوق القمر الصناعي (لو متسجل لينك)
        if (_showImagery && _imagery.isSet)
          TileLayer(
            key: ValueKey('imagery:${_imagery.url}'),
            urlTemplate: _imagery.url!,
            userAgentPackageName: 'com.example.finalpro1',
            maxNativeZoom: _imagery.maxNativeZoom,
          ),
        if (_showMoisture) PolygonLayer(polygons: _moistureCells),
        if (_showCompounds) ..._compoundLayers(),
        if (_showZones) ..._zoneLayers(),
        ..._waterNeedLayers(),
        ..._liveZoneLayers(),
        if (_showCoverage) _coverageLayer(),
        if (_showDensity) CircleLayer(circles: _heat),
        // وقت المسطرة / إضافة شجرة / الرسم: الدبوس والشجر ما ياخدوش الضغطة،
        // عشان النقطة تتحط على الخريطة حتى لو فوق شجرة.
        if (_showTrees && _leaders.isNotEmpty)
          PolylineLayer(polylines: _leaders),
        IgnorePointer(
          ignoring: _toolActive,
          child: MarkerLayer(markers: _markers),
        ),
        if (_showAlerts &&
            _showTrees &&
            !(_treesAsNodes && _zoomNow < _crownZoom))
          IgnorePointer(
            ignoring: _toolActive,
            child: MarkerLayer(markers: _alertMarkers()),
          ),
        if (_showSensors)
          IgnorePointer(
            ignoring: _toolActive,
            child: MarkerLayer(markers: _sensorMarkers()),
          ),
        _liveZoneLabels(),
        if (_showValves || _drawingPipe) ..._valveLayers(),
        if (_drawing) ..._draftLayers(),
        if (_measuring) ..._rulerLayers(),
        if (_myLocation != null)
          MarkerLayer(markers: [
            Marker(
              point: _myLocation!,
              width: 22,
              height: 22,
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF1A73E8),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 3),
                ),
              ),
            ),
          ]),
        RichAttributionWidget(
          alignment: AttributionAlignment.bottomLeft,
          attributions: [
            TextSourceAttribution(isStreet
                ? 'Tiles © Esri — HERE, Garmin, © OpenStreetMap contributors'
                : 'Tiles © Esri — Maxar, Earthstar Geographics'),
            if (_showImagery && _imagery.isSet)
              TextSourceAttribution(_imagery.capturedAt == null
                  ? _imagery.name
                  : '${_imagery.name} (${_imagery.capturedAt!.toIso8601String().substring(0, 10)})'),
          ],
        ),
      ],
    );
  }


  // ═══════════════════════ تصميم GIS للديسكتوب ═══════════════════════
  // الخريطة مالية الشاشة، وكل الأدوات لوحات زجاج شفافة فوقها.

  bool _layersOpen = false;
  bool _treesAsNodes = true; // كل شجرة نقطة لوحدها (بدل الدواير المرقّمة)
  List<Polyline> _leaders = const []; // خط من النقطة المزاحة لمكانها الحقيقي
  bool _irrigationOpen = false; // قايمة الري (زرار لوحده جنب Layers)

  static const double _popupW = 300;
  static const double _popupH = 240;

  SensorNode? _currentNode() {
    final sn = _selectedNode;
    if (sn == null) return null;
    for (final x in _hub.nodes) {
      if (x.id == sn.id) return x;
    }
    return null;
  }

  Widget _buildDesktop() {
    final node = _currentNode();
    final zone = _zone;
    final showResults = _query.trim().isNotEmpty && _visible.isNotEmpty;
    return Scaffold(
      backgroundColor: MapPalette.bg,
      body: LayoutBuilder(builder: (context, box) {
        final panelW = box.maxWidth >= 1250 ? 360.0 : 320.0;
        const gap = 20.0;
        const panelTop = 100.0;
        return Stack(
          children: [
            Positioned.fill(child: _flutterMap()),

            // تدرّج غامق خفيف فوق عشان الأزرار تبان على أي صورة
            const Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 150,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x9906140E), Color(0x0006140E)],
                    ),
                  ),
                ),
              ),
            ),

            // الصف اللي فوق: الأرقام + نوع الخريطة + الطبقات
            Positioned(
              left: gap,
              right: gap,
              top: gap,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Flexible(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: _summaryBar(),
                    ),
                  ),
                  const SizedBox(width: 16),
                  _basemapToggle(),
                  const SizedBox(width: 10),
                  _layersButton(),
                  const SizedBox(width: 10),
                  _irrigationButton(),
                ],
              ),
            ),

            if (showResults)
              Positioned(
                  left: gap, top: panelTop, width: 380, child: _resultsList()),

            // أزرار الخريطة (جنب اللوحة اليمين)
            Positioned(
              right: panelW + gap * 2,
              top: panelTop,
              child: _mapControls(),
            ),

            // مفتاح الألوان + المقياس
            Positioned(left: 64, bottom: gap, child: _legendBar()),

            // شريط الـ 24 ساعة
            if (_replay)
              Positioned(
                left: 64,
                right: panelW + gap * 2 + 60,
                bottom: gap + 60,
                child: _replayBar(),
              ),

            // لايف + الري + الطقس (تحت شريط الأرقام)
            if (!showResults)
              Positioned(
                left: gap,
                right: panelW + gap * 2 + 60,
                top: 80,
                child: Align(
                    alignment: Alignment.topLeft, child: _statusChips()),
              ),

            if (_loading) const Center(child: CircularProgressIndicator()),
            if (_error != null) _errorBanner(_error!),
            if (_showMoisture) _moistureLegend(60),
            if (_drawingPipe)
              _pipePanel()
            else if (_placingValve)
              _valvePlacePanel()
            else if (_selectedValve != null)
                _valveCard(_selectedValve!)
              else if (_measuring)
                  _rulerPanel()
                else if (_placingTree)
                    _treePlacePanel()
                  else if (_placingSensor)
                      _placePanel()
                    else if (_drawing)
                        _drawPanel()
                      else if (_selected == null && node != null)
                          _sensorCard(node)
                        else if (_selected == null && zone != null)
                            _zoneCard(zone),

            // اللوحة اليمين: تفاصيل الشجرة أو ملخص المنطقة
            Positioned(
              top: panelTop,
              right: gap,
              bottom: gap,
              width: panelW,
              child: GlassPanel(
                strong: true,
                radius: 22,
                padding: EdgeInsets.zero,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: _selected != null
                      ? _treeSide(_selected!)
                      : _overviewSide(),
                ),
              ),
            ),

            // قايمة الطبقات (فوق كل حاجة)
            if (_layersOpen || _irrigationOpen)
              Positioned(
                top: 76,
                right: gap,
                width: 300,
                bottom: gap,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: _scrollMenu(
                      _layersOpen ? _layersMenu() : _irrigationMenu()),
                ),
              ),
          ],
        );
      }),
    );
  }

  // ───────── شريط الأرقام (كل رقم بيفلتر الخريطة لما تدوس عليه) ─────────
  Widget _summaryBar() {
    final comp = _compound;
    final base = _all
        .where((t) =>
    t.isVerifiedInventory &&
        t.matches(_query) &&
        (comp == null || comp.contains(t.lat, t.lon)))
        .toList();
    int count(TreeStatus s) => base.where((t) => t.status == s).length;
    final thirsty = base.where((t) => t.needsIrrigation).length;
    final water = _data.waterUsedTodayPercent;

    Widget divider() => Container(
        width: 1,
        height: 34,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        color: MapPalette.stroke);

    return GlassPanel(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      radius: 18,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        _summaryStat('${base.length}', 'Trees', MapPalette.text, MapFilter.all),
        divider(),
        _summaryStat('${count(TreeStatus.healthy)}', 'Healthy',
            MapPalette.accentSoft, MapFilter.healthy),
        divider(),
        _summaryStat('${count(TreeStatus.attention)}', 'Attention',
            MapPalette.attention, MapFilter.attention),
        divider(),
        _summaryStat('${count(TreeStatus.critical)}', 'Critical',
            MapPalette.critical, MapFilter.attention),
        divider(),
        _summaryStat('$thirsty', 'Need water', MapPalette.water,
            MapFilter.needIrrigation),
        divider(),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${water.round()}%',
                  style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: MapPalette.text)),
              const SizedBox(height: 2),
              const Text('Water today',
                  style:
                  TextStyle(fontSize: 11.5, color: MapPalette.textMuted)),
            ],
          ),
        ),
        _filterMenu(),
      ]),
    );
  }

  Widget _summaryStat(String value, String label, Color color, MapFilter f) {
    final on = _filter == f && f != MapFilter.all;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _setFilter(_filter == f ? MapFilter.all : f),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: on ? Colors.white.withOpacity(.10) : null,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(value,
                  style: TextStyle(
                      fontSize: 22, fontWeight: FontWeight.w800, color: color)),
              const SizedBox(height: 2),
              Text(label,
                  style: const TextStyle(
                      fontSize: 11.5, color: MapPalette.textMuted)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _filterMenu() {
    return PopupMenuButton<MapFilter>(
      tooltip: 'Filter trees',
      onSelected: _setFilter,
      itemBuilder: (_) => [
        for (final f in MapFilter.values)
          CheckedPopupMenuItem<MapFilter>(
            value: f,
            checked: f == _filter,
            child: Text(f.label),
          ),
      ],
      child: Container(
        width: 44,
        height: 44,
        margin: const EdgeInsets.only(left: 4, right: 4),
        decoration: BoxDecoration(
          color: _filter == MapFilter.all
              ? Colors.transparent
              : MapPalette.accent.withOpacity(.22),
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Icon(Icons.tune_rounded,
            size: 20, color: MapPalette.textMuted),
      ),
    );
  }

  // ───────── نوع الخريطة + زرار الطبقات ─────────
  Widget _basemapToggle() {
    Widget seg(String label, Basemap b) {
      final on = _basemap == b;
      return Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _basemap = b),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? MapPalette.text : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(label,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                    color: on ? MapPalette.bg : MapPalette.textMuted)),
          ),
        ),
      );
    }

    return GlassPanel(
      padding: const EdgeInsets.all(4),
      radius: 16,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        seg('Satellite', Basemap.satellite),
        const SizedBox(width: 2),
        seg('Map', Basemap.street),
      ]),
    );
  }

  int get _activeLayerCount => [
    _showCompounds,
    _showTrees,
    _showSensors,
    _showZones,
    _showMoisture,
    _showDensity,
    _showCoverage,
    _showAlerts,
    _showImagery && _imagery.isSet,
  ].where((on) => on).length;

  /// قايمة بتتسحب بالعجلة أو بالماوس، وليها شريط تمرير ظاهر.
  Widget _scrollMenu(Widget child) => ScrollConfiguration(
    behavior: ScrollConfiguration.of(context).copyWith(dragDevices: {
      PointerDeviceKind.mouse,
      PointerDeviceKind.touch,
      PointerDeviceKind.trackpad,
    }),
    child: Scrollbar(
      controller: _menuScroll,
      thumbVisibility: true,
      child: SingleChildScrollView(controller: _menuScroll, child: child),
    ),
  );

  Widget _irrigationButton() {
    final active = _activeZones().length;
    return GlassPanel(
      padding: EdgeInsets.zero,
      radius: 16,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => setState(() {
            _irrigationOpen = !_irrigationOpen;
            if (_irrigationOpen) _layersOpen = false;
          }),
          child: SizedBox(
            height: 48,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.water_drop_rounded,
                    size: 19,
                    color: active > 0 ? _irrigBlue : MapPalette.accentSoft),
                const SizedBox(width: 8),
                Text(active > 0 ? 'Irrigation · $active on' : 'Irrigation',
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(width: 4),
                Icon(
                    _irrigationOpen
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 18,
                    color: MapPalette.textMuted),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _irrigationMenu() => GlassPanel(
    strong: true,
    padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          const Expanded(
            child: Text('Irrigation',
                style:
                TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          ),
          IconButton(
            tooltip: 'Close',
            icon: const Icon(Icons.close_rounded,
                size: 18, color: MapPalette.textMuted),
            onPressed: () => setState(() => _irrigationOpen = false),
          ),
        ]),
        ..._irrigationMenuItems().skip(2), // من غير الخط والعنوان
      ],
    ),
  );

  Widget _layersButton() {
    return GlassPanel(
      padding: EdgeInsets.zero,
      radius: 16,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => setState(() {
            _layersOpen = !_layersOpen;
            if (_layersOpen) _irrigationOpen = false;
          }),
          child: SizedBox(
            height: 48,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.layers_rounded,
                    size: 19, color: MapPalette.accentSoft),
                const SizedBox(width: 8),
                const Text('Layers',
                    style:
                    TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(width: 8),
                Container(
                  padding:
                  const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: MapPalette.accent.withOpacity(.22),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text('$_activeLayerCount',
                      style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: MapPalette.accentSoft)),
                ),
                const SizedBox(width: 4),
                Icon(
                    _layersOpen
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 18,
                    color: MapPalette.textMuted),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _layersMenu() {
    final hasFresh = _hub.nodes.any((n) => n.isFresh);
    return GlassPanel(
      strong: true,
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Expanded(
              child: Text('Map layers',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            ),
            IconButton(
              tooltip: 'Close',
              icon: const Icon(Icons.close_rounded,
                  size: 18, color: MapPalette.textMuted),
              onPressed: () => setState(() => _layersOpen = false),
            ),
          ]),
          _darkSwitch(Icons.park_rounded,
              'Trees', _showTrees,
                  (v) {
                _showTrees = v;
                _rebuildLayers();
              }),
          _darkSwitch(Icons.location_on_rounded, 'Tree pins',
              _treesAsNodes, (v) {
                _treesAsNodes = v;
                _rebuildLayers();
              }, note: _treesAsNodes
                  ? 'One pin per tree; +N when trees are too close, zoom in to split'
                  : 'Off = grouped into numbered circles'),
          _darkSwitch(Icons.crop_square_rounded, 'Compounds', _showCompounds,
                  (v) => setState(() => _showCompounds = v)),
          _darkSwitch(Icons.sensors_rounded, 'Sensors', _showSensors,
                  (v) => setState(() => _showSensors = v)),
          _darkSwitch(Icons.grid_view_rounded, 'Irrigation zones', _showZones,
                  (v) => setState(() => _showZones = v)),
          _darkSwitch(
            Icons.water_drop_outlined,
            'Soil moisture (estimated)',
            _showMoisture,
            hasFresh
                ? (v) {
              _showMoisture = v;
              _rebuildLayers();
            }
                : null,
            note: hasFresh ? null : 'Needs fresh sensor readings',
          ),
          _darkSwitch(Icons.blur_on_rounded, 'Tree density', _showDensity, (v) {
            _showDensity = v;
            _rebuildLayers();
          }),
          const Divider(color: MapPalette.stroke, height: 14),
          _darkSwitch(
            Icons.satellite_alt_rounded,
            _imagery.isSet ? _imagery.name : 'High-res imagery',
            _showImagery && _imagery.isSet,
            _imagery.isSet ? (v) => setState(() => _showImagery = v) : null,
            note: _imagery.isSet ? 'Drone / orthophoto, up to zoom ${_imagery.maxNativeZoom}' : 'No imagery link yet',
          ),
          if (_data.canEdit)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _editImagery,
                icon: const Icon(Icons.link_rounded, size: 16),
                label: Text(_imagery.isSet ? 'Change imagery link' : 'Add imagery link',
                    style: const TextStyle(fontSize: 12.5)),
              ),
            ),
          _darkSwitch(Icons.radar_rounded, 'Sensor coverage (300 m)',
              _showCoverage, (v) => setState(() => _showCoverage = v),
              note: _showCoverage ? '${_uncoveredTrees()} trees outside coverage' : null),
          _darkSwitch(Icons.location_on_outlined, 'Alerts on map', _showAlerts,
                  (v) => setState(() => _showAlerts = v)),
          _darkSwitch(Icons.palette_outlined, 'Colour by species', _colorBySpecies,
                  (v) {
                _colorBySpecies = v;
                _rebuildLayers();
              }),
          _darkSwitch(Icons.science_outlined, 'Demo trees', gShowDemoInventory,
                  (v) {
                gShowDemoInventory = v;
                _refresh();
              }, note: 'Off = only trees placed by GPS, CSV or on the map'),
        ],
      ),
    );
  }

  Widget _darkSwitch(
      IconData icon, String label, bool value, ValueChanged<bool>? onChanged,
      {String? note}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(children: [
        Icon(icon,
            size: 18,
            color: onChanged == null
                ? MapPalette.textFaint
                : MapPalette.accentSoft),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: TextStyle(
                      fontSize: 13,
                      color: onChanged == null
                          ? MapPalette.textFaint
                          : MapPalette.text)),
              if (note != null)
                Text(note,
                    style: const TextStyle(
                        fontSize: 10.5, color: MapPalette.textFaint)),
            ],
          ),
        ),
        Transform.scale(
          scale: .8,
          child: Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: Colors.white,
            activeTrackColor: MapPalette.accent,
            inactiveThumbColor: MapPalette.textMuted,
            inactiveTrackColor: Colors.white.withOpacity(.10),
          ),
        ),
      ]),
    );
  }

  // ───────── الزوم والبوصلة والأدوات ─────────
  Widget _mapControls() {
    final rot = _camera?.rotation ?? 0;
    Widget line() => Container(width: 26, height: 1, color: MapPalette.stroke);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      GlassPanel(
        padding: EdgeInsets.zero,
        radius: 14,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          GlassIconButton(
              icon: Icons.add_rounded,
              tooltip: 'Zoom in',
              onTap: () => _zoomBy(1)),
          line(),
          GlassIconButton(
              icon: Icons.remove_rounded,
              tooltip: 'Zoom out',
              onTap: () => _zoomBy(-1)),
        ]),
      ),
      const SizedBox(height: 10),
      GlassPanel(
        padding: EdgeInsets.zero,
        radius: 14,
        child: Tooltip(
          message: 'Reset north',
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () {
                if (_mapReady) _mapController.rotate(0);
              },
              child: SizedBox(
                width: 46,
                height: 46,
                child: Center(
                  child: Transform.rotate(
                    angle: -rot * math.pi / 180,
                    child: const Icon(Icons.navigation_rounded,
                        size: 20, color: MapPalette.critical),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 10),
      GlassPanel(
        padding: EdgeInsets.zero,
        radius: 14,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          GlassIconButton(
              icon: Icons.near_me_rounded,
              tooltip: 'My location',
              onTap: _goToMyLocation),
          line(),
          GlassIconButton(
              icon: Icons.fit_screen_rounded,
              tooltip: 'Fit to trees',
              onTap: _fitToVisible),
          line(),
          GlassIconButton(
              icon: Icons.water_drop_outlined,
              tooltip: 'Nearest tree needing water',
              onTap: _nearestThirsty),
          line(),
          GlassIconButton(
              icon: Icons.sensors_rounded,
              tooltip: 'Add sensor',
              active: _placingSensor,
              onTap: _startPlacingSensor),
          line(),
          GlassIconButton(
              icon: Icons.add_location_alt_outlined,
              tooltip: 'Add tree (map or GPS)',
              active: _placingTree,
              onTap: _startPlacingTree),
          line(),
          GlassIconButton(
              icon: Icons.upload_file_rounded,
              tooltip: 'Import tree inventory (CSV)',
              onTap: _importCsv),
          line(),
          GlassIconButton(
              icon: Icons.straighten_rounded,
              tooltip: 'Measure distance / area',
              active: _measuring,
              onTap: _toggleRuler),
          line(),
          GlassIconButton(
              icon: Icons.ios_share_rounded,
              tooltip: 'Copy GeoJSON',
              onTap: _copyGeoJson),
        ]),
      ),
    ]);
  }

  void _zoomBy(double delta) {
    if (!_mapReady) return;
    final cam = _mapController.camera;
    _mapController.move(
        cam.center, (cam.zoom + delta).clamp(3.0, _maxZoom).toDouble());
  }

  /// مقياس حقيقي من الزوم وخط العرض: (عرض الخط بالبكسل، النص).
  MapEntry<double, String>? _scaleInfo() {
    final cam = _camera;
    if (cam == null) return null;
    final metersPerPixel = 156543.03392 *
        math.cos(cam.center.latitude * math.pi / 180) /
        math.pow(2, cam.zoom);
    final target = metersPerPixel * 90;
    const steps = [
      1, 2, 5, 10, 20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000,
      50000, 100000
    ];
    double nice = steps.first.toDouble();
    for (final st in steps) {
      if (st <= target) nice = st.toDouble();
    }
    final label =
    nice >= 1000 ? '${(nice / 1000).round()} km' : '${nice.round()} m';
    return MapEntry(nice / metersPerPixel, label);
  }

  Widget _legendBar() {
    final scale = _scaleInfo();
    const edge = BorderSide(color: MapPalette.textMuted, width: 2);
    return GlassPanel(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      radius: 14,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (_colorBySpecies)
          ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: _speciesLegend())
        else ...[
          const LegendDot(AppColors.healthy, 'Healthy'),
          const SizedBox(width: 16),
          const LegendDot(AppColors.attention, 'Attention'),
          const SizedBox(width: 16),
          const LegendDot(AppColors.critical, 'Critical'),
          const SizedBox(width: 16),
          const LegendDot(MapPalette.noData, 'No data'),
        ],
        if (scale != null) ...[
          const SizedBox(width: 16),
          Container(width: 1, height: 18, color: MapPalette.stroke),
          const SizedBox(width: 16),
          Container(
            width: scale.key,
            height: 6,
            decoration: const BoxDecoration(
                border: Border(left: edge, right: edge, bottom: edge)),
          ),
          const SizedBox(width: 8),
          Text(scale.value,
              style: const TextStyle(
                  fontSize: 12, color: MapPalette.textMuted)),
        ],
      ]),
    );
  }

  // ───────── الـ popup اللي فوق الشجرة المختارة ─────────
  Marker _popupMarker(MapTree t) => Marker(
    point: LatLng(t.lat, t.lon),
    width: _popupW,
    height: _popupH,
    alignment: Alignment.topCenter,
    child: Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: EdgeInsets.only(
            bottom: _treesAsNodes && _zoomNow < _crownZoom ? 64 : 30),
        child: _treePopup(t),
      ),
    ),
  );

  Widget _treePopup(MapTree t) {
    final c = _color(t);
    final r = t.record;
    final m = t.moisture;
    final shortId = t.id.startsWith('sz-') ? t.id.substring(3) : t.id;
    const grey = Color(0xFF5A7468);

    Widget stat(String label, String value) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F6F3),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 10.5, color: grey)),
          const SizedBox(height: 2),
          Text(value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF13211A))),
        ],
      ),
    );

    return Material(
      type: MaterialType.transparency,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.bottomCenter,
        children: [
          Positioned(
            bottom: -6,
            child: Transform.rotate(
              angle: math.pi / 4,
              child: Container(width: 14, height: 14, color: Colors.white),
            ),
          ),
          Container(
            width: _popupW,
            padding: const EdgeInsets.fromLTRB(14, 12, 6, 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                    color: Colors.black.withOpacity(.35),
                    blurRadius: 24,
                    offset: const Offset(0, 8)),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: c.withOpacity(.16),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(Icons.park_rounded, color: c, size: 22),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Tree #$shortId',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF13211A))),
                        const SizedBox(height: 2),
                        Text(t.species,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5, color: grey)),
                      ],
                    ),
                  ),
                  _statusChip(t, light: true),
                  IconButton(
                    tooltip: 'Close',
                    visualDensity: VisualDensity.compact,
                    iconSize: 18,
                    color: grey,
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => _select(null),
                  ),
                ]),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Row(children: [
                    Expanded(
                        child: stat(
                            t.isEstimated ? 'Moisture*' : 'Moisture',
                            m == null ? '—' : '${m.toStringAsFixed(0)}%')),
                    const SizedBox(width: 6),
                    Expanded(
                        child: stat(
                            'Temp',
                            r == null
                                ? '—'
                                : '${r.temperature.toStringAsFixed(0)}°C')),
                    const SizedBox(width: 6),
                    Expanded(child: stat('Watered', _ago(r?.lastWatered))),
                  ]),
                ),
                const SizedBox(height: 4),
                Row(children: [
                  Expanded(
                    child: Text(
                        t.isEstimated
                            ? '* estimated from nearby sensors'
                            : (r == null
                            ? 'No sensor linked'
                            : t.irrigationLabel),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 10.5, color: grey)),
                  ),
                  TextButton(
                    onPressed: r == null ? null : () => _openDetails(t),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF16834F),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('View details →',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ]),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusChip(MapTree t, {bool light = false}) {
    final c = _color(t);
    final label = t.status?.label ?? 'No data';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: c.withOpacity(light ? .16 : .22),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(label,
          style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: light ? Color.lerp(c, Colors.black, .35) : c)),
    );
  }

  String _ago(DateTime? at) {
    if (at == null) return '—';
    final d = DateTime.now().difference(at);
    if (d.inMinutes < 1) return 'now';
    if (d.inMinutes < 60) return '${d.inMinutes} min';
    if (d.inHours < 48) return '${d.inHours} h';
    return '${d.inDays} d';
  }

  String _date(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  // ───────── قطع صغيرة للوحة اليمين ─────────
  Widget _sideCard({required Widget child}) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: MapPalette.tile,
      borderRadius: BorderRadius.circular(16),
    ),
    child: child,
  );

  Widget _sideTitle(String title, {String? action, VoidCallback? onAction}) =>
      Row(children: [
        Expanded(
          child: Text(title,
              style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: MapPalette.text)),
        ),
        if (action != null)
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              foregroundColor: MapPalette.accentSoft,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              minimumSize: const Size(0, 28),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(action,
                style:
                const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          ),
      ]);

  Widget _kvDark(String k, String v, {Color? color}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(
        child: Text(k,
            style: const TextStyle(
                fontSize: 12.5, color: MapPalette.textMuted)),
      ),
      const SizedBox(width: 10),
      Flexible(
        child: Text(v,
            textAlign: TextAlign.right,
            style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: color ?? MapPalette.text)),
      ),
    ]),
  );

  Widget _pill(String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: color.withOpacity(.18),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(text,
        style: TextStyle(
            fontSize: 11, fontWeight: FontWeight.w700, color: color)),
  );

  Widget _healthLine(String label, int n, int total, Color color) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(children: [
      Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Text(label,
            style:
            const TextStyle(fontSize: 12.5, color: MapPalette.text)),
      ),
      Text('$n',
          style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: MapPalette.text)),
      SizedBox(
        width: 46,
        child: Text(total == 0 ? '0%' : '${(n * 100 / total).round()}%',
            textAlign: TextAlign.right,
            style: const TextStyle(
                fontSize: 11.5, color: MapPalette.textFaint)),
      ),
    ]),
  );

  // ───────── اللوحة اليمين: ملخص المنطقة (مفيش شجرة مختارة) ─────────
  Widget _overviewSide() {
    final verified = _visible.where((t) => t.isVerifiedInventory).toList();
    int count(TreeStatus? s) => verified.where((t) => t.status == s).length;
    final total = verified.length;
    final healthy = count(TreeStatus.healthy);
    final attention = count(TreeStatus.attention);
    final critical = count(TreeStatus.critical);
    final offline = count(TreeStatus.offline);
    final noData = count(null);
    final known = healthy + attention + critical + offline;

    final fresh = _hub.nodes.where((n) => n.isFresh).toList();
    final values =
    fresh.map((n) => n.soilMoisture).whereType<double>().toList();
    final avg = values.isEmpty
        ? null
        : values.reduce((a, b) => a + b) / values.length;
    final live = fresh.isNotEmpty;
    final allSim = live && fresh.every((n) => n.simulated);
    final alerts = _data.alerts.take(3).toList();
    final comp = _compound;

    final parts = <MapEntry<int, Color>>[
      MapEntry(healthy, AppColors.healthy),
      MapEntry(attention, AppColors.attention),
      MapEntry(critical, AppColors.critical),
      MapEntry(offline, AppColors.offline),
      MapEntry(noData, MapPalette.noData),
    ];

    return ListView(
      key: const ValueKey('overview'),
      padding: const EdgeInsets.all(20),
      children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(comp?.name ?? 'All areas',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(
                    comp == null
                        ? '$total $kTreeCountLabel'
                        : '${_fmtArea(comp.areaSquareMeters)} · $total $kTreeCountLabel',
                    style: const TextStyle(
                        fontSize: 12, color: MapPalette.textMuted)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _pill(
              !live ? 'No live data' : (allSim ? 'Simulated' : 'Live'),
              !live
                  ? MapPalette.textMuted
                  : (allSim ? MapPalette.attention : MapPalette.accentSoft)),
        ]),
        const SizedBox(height: 18),

        // صحة الأشجار
        _sideCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sideTitle('Tree health'),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  height: 10,
                  child: total == 0
                      ? Container(color: Colors.white.withOpacity(.08))
                      : Row(children: [
                    for (final p in parts)
                      if (p.key > 0)
                        Expanded(
                            flex: p.key,
                            child: Container(color: p.value)),
                  ]),
                ),
              ),
              const SizedBox(height: 12),
              _healthLine('Healthy', healthy, total, AppColors.healthy),
              _healthLine('Attention', attention, total, AppColors.attention),
              _healthLine('Critical', critical, total, AppColors.critical),
              if (offline > 0)
                _healthLine('Offline', offline, total, AppColors.offline),
              _healthLine('No data', noData, total, MapPalette.noData),
              if (total > 0 && known == 0) ...[
                const SizedBox(height: 8),
                const Text(
                    'Health appears once sensors report. Turn on the demo simulation below, or connect a sensor.',
                    style: TextStyle(
                        fontSize: 11.5, color: MapPalette.textFaint)),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),

        // الرطوبة والحساسات
        _sideCard(
          child: Row(children: [
            RingGauge(
              value: avg,
              color: avg == null ? MapPalette.noData : moistureColor(avg),
              label: avg == null ? '—' : '${avg.round()}%',
              caption: 'moisture',
              size: 80,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(children: [
                _kvDark('Sensors reporting',
                    '${fresh.length}/${_hub.nodes.length}'),
                _kvDark('Unread alerts', '${_data.unreadAlerts.length}'),
                _kvDark('Water today',
                    '${_data.waterUsedTodayPercent.round()}%',
                    color: MapPalette.water),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 14),

        // المحاكي
        _sideCard(
          child: Row(children: [
            const Icon(Icons.play_circle_outline_rounded,
                color: MapPalette.accentSoft, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Demo simulation',
                      style: TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(
                      _hub.simulatorOn
                          ? 'Sample readings every 20 s'
                          : 'Off: showing stored values only',
                      style: const TextStyle(
                          fontSize: 11, color: MapPalette.textFaint)),
                ],
              ),
            ),
            if (_simBusy)
              const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: MapPalette.accentSoft))
            else
              Switch(
                value: _hub.simulatorOn,
                onChanged: _toggleSim,
                activeThumbColor: Colors.white,
                activeTrackColor: MapPalette.accent,
                inactiveThumbColor: MapPalette.textMuted,
                inactiveTrackColor: Colors.white.withOpacity(.10),
              ),
          ]),
        ),
        const SizedBox(height: 14),

        // مناطق الري
        _sideCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sideTitle('Irrigation zones',
                  action: 'Open controls',
                  onAction: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const IrrigationScreen()))),
              const SizedBox(height: 6),
              if (_hub.zones.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 4),
                  child: Text('No irrigation zones yet.',
                      style: TextStyle(
                          fontSize: 12.5, color: MapPalette.textMuted)),
                )
              else
                for (final z in _hub.zones.take(5)) _zoneLine(z),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                if (_zone != null || _compound != null)
                  _ghostButton(
                      Icons.public_rounded, 'All areas', _showAllAreas),
                _ghostButton(Icons.add_rounded, 'Draw zone',
                        () => _startDrawing(DrawKind.zone)),
              ]),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // آخر التنبيهات
        _sideCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sideTitle('Recent alerts',
                  action: 'View all',
                  onAction: () => AppNav.instance.goTo(AppTab.alerts)),
              const SizedBox(height: 6),
              if (alerts.isEmpty)
                const Text('No alerts.',
                    style:
                    TextStyle(fontSize: 12.5, color: MapPalette.textMuted))
              else
                for (final a in alerts) _alertLine(a),
            ],
          ),
        ),
      ],
    );
  }

  Widget _zoneLine(CompoundModel z) {
    final m = _hub.zoneStatus(z).moisture;
    final selected = _zone?.id == z.id;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _selectZone(z),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
          decoration: BoxDecoration(
            color: selected ? Colors.white.withOpacity(.08) : null,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(children: [
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: m == null ? MapPalette.noData : moistureColor(m),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(z.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5)),
            ),
            Text(m == null ? '—' : '${m.round()}%',
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: m != null && m < IrrigationHub.moistureTarget
                        ? MapPalette.attention
                        : MapPalette.text)),
          ]),
        ),
      ),
    );
  }

  Widget _alertLine(AlertModel a) {
    final color = a.severity == AlertSeverity.critical
        ? MapPalette.critical
        : a.severity == AlertSeverity.attention
        ? MapPalette.attention
        : MapPalette.water;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 8,
          height: 8,
          margin: const EdgeInsets.only(top: 5),
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(a.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text('${a.treeName} · ${_ago(a.createdAt)} ago',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 11, color: MapPalette.textFaint)),
            ],
          ),
        ),
      ]),
    );
  }

  Widget _ghostButton(IconData icon, String label, VoidCallback onTap) =>
      OutlinedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 16),
        label: Text(label, style: const TextStyle(fontSize: 12.5)),
        style: OutlinedButton.styleFrom(
          foregroundColor: MapPalette.text,
          side: const BorderSide(color: MapPalette.stroke),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12)),
        ),
      );

  // ───────── اللوحة اليمين: تفاصيل الشجرة المختارة ─────────
  Widget _treeSide(MapTree t) {
    final r = t.record;
    final c = _color(t);
    final m = t.moisture;
    final shortId = t.id.startsWith('sz-') ? t.id.substring(3) : t.id;
    final hist = r?.moistureHistory ?? const <double>[];

    return ListView(
      key: ValueKey('tree-${t.id}'),
      padding: const EdgeInsets.all(20),
      children: [
        Row(children: [
          IconButton(
            tooltip: 'Back to overview',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.arrow_back_rounded,
                color: MapPalette.text, size: 20),
            onPressed: () => _select(null),
          ),
          const SizedBox(width: 4),
          const Expanded(
            child: Text('Tree details',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          ),
          _statusChip(t),
        ]),
        const SizedBox(height: 16),
        Row(children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: c.withOpacity(.18),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(Icons.park_rounded, color: c, size: 34),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Tree #$shortId',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 19, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(t.species,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 13, color: MapPalette.textMuted)),
                if (r != null && r.zone.isNotEmpty)
                  Text('Zone ${r.zone}',
                      style: const TextStyle(
                          fontSize: 12, color: MapPalette.textFaint)),
              ],
            ),
          ),
        ]),
        const SizedBox(height: 18),

        // الرطوبة + قراءات الحساس
        _sideCard(
          child: Row(children: [
            RingGauge(
              value: m,
              color: m == null ? MapPalette.noData : moistureColor(m),
              label: m == null ? '—' : '${m.round()}%',
              caption: t.isEstimated ? 'estimated' : 'moisture',
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(children: [
                _kvDark('Temperature',
                    r == null ? '—' : '${r.temperature.toStringAsFixed(1)}°C'),
                _kvDark('Humidity',
                    r == null ? '—' : '${r.humidity.toStringAsFixed(0)}%'),
                _kvDark('Water level',
                    r == null ? '—' : '${r.waterLevel.toStringAsFixed(0)}%'),
                _kvDark(
                    'Sensor',
                    r == null
                        ? 'Not linked'
                        : (t.hasSensor ? 'Online' : 'Offline'),
                    color: r == null
                        ? MapPalette.textMuted
                        : (t.hasSensor
                        ? MapPalette.accentSoft
                        : MapPalette.attention)),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 14),

        // تاريخ الرطوبة
        _sideCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sideTitle(hist.length >= 2
                  ? 'Soil moisture, last ${hist.length} readings'
                  : 'Soil moisture history'),
              const SizedBox(height: 12),
              if (hist.length < 2)
                const Text('No history recorded for this tree yet.',
                    style: TextStyle(
                        fontSize: 12.5, color: MapPalette.textMuted))
              else
                SizedBox(
                  height: 96,
                  width: double.infinity,
                  child: CustomPaint(
                      painter: SparklinePainter(hist, MapPalette.accent)),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // بيانات الشجرة
        _sideCard(
          child: Column(children: [
            _kvDark('Irrigation', t.irrigationLabel),
            _kvDark('Last watered',
                r?.lastWatered == null ? '—' : '${_ago(r!.lastWatered)} ago'),
            if (r != null) _kvDark('Planted', _date(r.plantedAt)),
            _kvDark('Location',
                '${t.lat.toStringAsFixed(5)}, ${t.lon.toStringAsFixed(5)}'),
            _kvDark('Source',
                t.isDemoInventory ? 'Demo inventory' : 'Field record'),
            if (t.isEstimated)
              _kvDark('Estimate',
                  '${t.estimateSources} sensor(s), nearest ${t.estimateNearest?.toStringAsFixed(0) ?? '—'} m'),
            if (t.description.isNotEmpty && !t.isDemoInventory)
              _kvDark('Notes', t.description),
          ]),
        ),
        const SizedBox(height: 18),

        Row(children: [
          Expanded(
            child: ElevatedButton.icon(
              onPressed: r == null ? null : () => _openDetails(t),
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: const Text('Full details'),
              style: ElevatedButton.styleFrom(
                backgroundColor: MapPalette.accent,
                foregroundColor: MapPalette.bg,
                disabledBackgroundColor: Colors.white.withOpacity(.08),
                disabledForegroundColor: MapPalette.textFaint,
                padding: const EdgeInsets.symmetric(vertical: 14),
                textStyle: const TextStyle(fontWeight: FontWeight.w700),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => const IrrigationScreen())),
              icon: const Icon(Icons.water_drop_outlined, size: 18),
              label: const Text('Irrigation'),
              style: OutlinedButton.styleFrom(
                foregroundColor: MapPalette.text,
                side: const BorderSide(color: MapPalette.stroke),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
            ),
          ),
        ]),
        if (r == null) ...[
          const SizedBox(height: 10),
          const Text('No sensor is linked to this tree yet.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11.5, color: MapPalette.textFaint)),
        ],
      ],
    );
  }
  // ───────── المحاكي ─────────
  bool _simBusy = false;

  CompoundModel? _simArea() {
    if (_compound != null) return _compound;
    for (final c in _data.compounds) {
      if (c.id == kDefaultCompoundId) return c;
    }
    return _data.compounds.isEmpty ? null : _data.compounds.first;
  }

  Future<void> _toggleSim(bool on) async {
    if (_simBusy) return;
    if (!on) {
      _hub.setSimulator(false);
      return;
    }
    void toast(String m) => ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(m)));
    setState(() => _simBusy = true);
    try {
      if (!_hub.nodes.any((n) => n.simulated)) {
        final area = _simArea();
        if (area == null) {
          toast('Draw an area on the map first.');
          return;
        }
        final n = await _hub.createDemoSensors(area, count: 8);
        if (n == 0) {
          toast('Could not create demo sensors. Are you signed in?');
          return;
        }
      }
      _hub.setSimulator(true);
    } finally {
      if (mounted) setState(() => _simBusy = false);
    }
  }

  Widget _tool(IconData icon, String tip, VoidCallback onTap) {
    return Material(
      color: Colors.white,
      shape: const CircleBorder(),
      elevation: 3,
      child: IconButton(
        tooltip: tip,
        icon: Icon(icon, color: AppColors.primary),
        onPressed: onTap,
      ),
    );
  }

  List<Widget> _compoundLayers() {
    final polygons = <Polygon>[];
    final circles = <CircleMarker>[];
    for (final c in _data.compounds) {
      final on = _compound?.id == c.id;
      final fill = AppColors.primary.withOpacity(on ? .18 : .07);
      if (c.isPolygon) {
        polygons.add(Polygon(
          points: [for (final p in c.polygon) LatLng(p.lat, p.lon)],
          color: fill,
          borderColor: AppColors.primary,
          borderStrokeWidth: on ? 3 : 1.5,
        ));
      } else {
        circles.add(CircleMarker(
          point: LatLng(c.latitude, c.longitude),
          radius: c.radiusMeters,
          useRadiusInMeter: true,
          color: fill,
          borderColor: AppColors.primary,
          borderStrokeWidth: on ? 3 : 1.5,
        ));
      }
    }
    return [PolygonLayer(polygons: polygons), CircleLayer(circles: circles)];
  }

  List<Widget> _draftLayers() {
    final layers = <Widget>[];
    if (_draft.length >= 3) {
      layers.add(PolygonLayer(polygons: [
        Polygon(
          points: List.of(_draft),
          color: AppColors.primary.withOpacity(.15),
          borderColor: AppColors.primary,
          borderStrokeWidth: 3,
        ),
      ]));
    } else if (_draft.length == 2) {
      layers.add(PolylineLayer(polylines: [
        Polyline(
            points: List.of(_draft), color: AppColors.primary, strokeWidth: 3),
      ]));
    }
    layers.add(CircleLayer(circles: [
      for (final p in _draft)
        CircleMarker(
          point: p,
          radius: 7,
          useRadiusInMeter: false,
          color: Colors.white,
          borderColor: AppColors.primary,
          borderStrokeWidth: 3,
        ),
    ]));
    return layers;
  }

  Widget _drawPanel() {
    final enough = _draft.length >= 3;
    final area = enough ? CompoundModel.polygonAreaM2(_draftPoints) : 0.0;
    return Positioned(
      left: 16,
      right: _cardRight,
      width: _cardWidth,
      bottom: _cardBottom,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(color: Colors.black.withOpacity(.18), blurRadius: 18),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                _drawKind == DrawKind.zone
                    ? 'Draw irrigation zone'
                    : 'Draw compound area',
                style: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(
              enough
                  ? '${_draft.length} points  •  ${_fmtArea(area)}'
                  : 'Tap the map to place corners (${_draft.length}/3 minimum).',
              style:
              const TextStyle(fontSize: 13, color: AppColors.textGrey),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                TextButton.icon(
                  onPressed: _draft.isEmpty ? null : _undoPoint,
                  icon: const Icon(Icons.undo_rounded, size: 18),
                  label: const Text('Undo'),
                ),
                const Spacer(),
                TextButton(
                    onPressed: _cancelDrawing, child: const Text('Cancel')),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: enough ? _finishDrawing : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('Finish'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _compoundStatsCard(CompoundModel c) {
    final inside = _all
        .where((t) => t.isVerifiedInventory && c.contains(t.lat, t.lon))
        .toList();
    final ha = c.areaSquareMeters / 10000;
    final density = ha > 0 ? inside.length / ha : 0.0;
    final withSensor = inside.where((t) => t.hasSensor).length;
    final orange = inside.where((t) => t.isOrange).length;
    final thirsty = inside.where((t) => t.needsIrrigation).length;
    final attention = inside
        .where((t) =>
    t.status == TreeStatus.attention ||
        t.status == TreeStatus.critical)
        .length;

    Widget stat(String label, String value) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(value,
              style: const TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w700)),
          Text(label,
              style: const TextStyle(
                  fontSize: 11, color: AppColors.textGrey)),
        ],
      ),
    );

    return Positioned(
      left: 16,
      right: _cardRight,
      width: _cardWidth,
      bottom: _cardBottom,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(color: Colors.black.withOpacity(.18), blurRadius: 18),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.holiday_village_outlined,
                  color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(c.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w700)),
              ),
              Text(c.isPolygon ? 'Polygon' : 'Circle',
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textGrey)),
            ]),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                stat('Area', _fmtArea(c.areaSquareMeters)),
                stat('Trees', '${inside.length}'),
                stat('Trees / ha', density.round().toString()),
                stat('Orange', '$orange'),
                stat('With sensors', '$withSensor'),
                stat('Need water', '$thirsty'),
                stat('Attention', '$attention'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _searchBar() {
    return Container(
      height: 52,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(.12), blurRadius: 12),
        ],
      ),
      child: TextField(
        controller: _searchCtrl,
        focusNode: _searchFocus,
        onChanged: _onQueryChanged,
        onTap: () => setState(() {}),
        textInputAction: TextInputAction.search,
        onSubmitted: (_) {
          if (_visible.isNotEmpty) _focusTree(_visible.first);
        },
        decoration: InputDecoration(
          hintText: 'Search by name, type or ID...',
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: _query.isEmpty
              ? null
              : IconButton(
            icon: const Icon(Icons.close_rounded),
            onPressed: () {
              _searchCtrl.clear();
              _onQueryChanged('');
            },
          ),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(vertical: 15),
        ),
      ),
    );
  }

  Widget _resultsList() {
    final items = _visible.take(6).toList();
    return Container(
      margin: const EdgeInsets.only(top: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(.12), blurRadius: 12),
        ],
      ),
      child: Column(
        children: [
          for (final t in items)
            ListTile(
              dense: true,
              leading: Icon(Icons.park_rounded,
                  color: t.status == null
                      ? AppColors.textGrey
                      : AppColors.statusColor(t.status!)),
              title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('ID ${t.id} • ${t.statusLabel}',
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () => _focusTree(t),
            ),
          if (_visible.length > items.length)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text('+${_visible.length - items.length} more on the map',
                  style:
                  const TextStyle(fontSize: 12, color: AppColors.textGrey)),
            ),
        ],
      ),
    );
  }

  List<Marker> _sensorMarkers() {
    return [
      for (final n in _hub.nodes)
        Marker(
          point: LatLng(n.lat, n.lon),
          width: 64,
          height: 64,
          child: GestureDetector(
            onTap: () {
              if (_drawing || _placingSensor || _measuring || _placingTree) {
                return;
              }
              _selectNode(n);
            },
            child: Center(child: _sensorDot(n)),
          ),
        ),
    ];
  }

  List<Widget> _zoneLayers() {
    const blue = Color(0xFF1E6FD9);
    final polys = <Polygon>[];
    for (final z in _hub.zones) {
      if (!z.isPolygon) continue;
      final on = _zone?.id == z.id;
      polys.add(Polygon(
        points: [for (final p in z.polygon) LatLng(p.lat, p.lon)],
        color: blue.withOpacity(on ? .22 : .10),
        borderColor: blue,
        borderStrokeWidth: on ? 3 : 1.5,
      ));
    }
    // اسم المنطقة + المية اللي اتصرفت فيها النهارده
    final labels = <Marker>[
      for (final z in _hub.zones)
        if (_hub.activeEventFor(z.id) == null && !_showEt && !_showSchedule)
          Marker(
            point: LatLng(z.latitude, z.longitude),
            width: 200,
            height: 32,
            child: Center(
              child: _mapLabel(
                icon: Icons.opacity_rounded,
                color: MapPalette.water,
                text: '${z.name} · ${_litersToday(z.id).round()} L today',
              ),
            ),
          ),
    ];
    return [PolygonLayer(polygons: polys), MarkerLayer(markers: labels)];
  }

  Widget _zoneMenu() {
    return PopupMenuButton<String>(
      onSelected: (v) {
        if (v == '__draw_zone__') {
          _startDrawing(DrawKind.zone);
        } else if (v == '__split__') {
          _splitIntoZones();
        } else if (v == '__irrigation__') {
          Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const IrrigationScreen()));
        } else if (v != '__none__') {
          _selectZone(_hub.zones.firstWhere((z) => z.id == v));
        }
      },
      itemBuilder: (_) => [
        if (_hub.zones.isEmpty)
          const PopupMenuItem(
              enabled: false, value: '__none__', child: Text('No zones yet')),
        for (final z in _hub.zones)
          PopupMenuItem(
              value: z.id,
              child: Text('${z.name}  •  ${_fmtArea(z.areaSquareMeters)}')),
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: '__draw_zone__',
          child: Row(children: [
            Icon(Icons.draw_outlined, size: 20),
            SizedBox(width: 8),
            Text('Draw irrigation zone'),
          ]),
        ),
        const PopupMenuItem(
          value: '__split__',
          child: Row(children: [
            Icon(Icons.grid_view_rounded, size: 20),
            SizedBox(width: 8),
            Text('Split compound into 4 zones'),
          ]),
        ),
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: '__irrigation__',
          child: Row(children: [
            Icon(Icons.water_drop_outlined, size: 20),
            SizedBox(width: 8),
            Text('Irrigation controls & log'),
          ]),
        ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(color: Colors.black.withOpacity(.10), blurRadius: 8),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.grid_view_rounded,
                size: 18, color: AppColors.primary),
            const SizedBox(width: 8),
            Text(_zone?.name ?? 'Zones',
                style: const TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w600)),
            const Icon(Icons.arrow_drop_down_rounded),
          ],
        ),
      ),
    );
  }

  Widget _badge(String text, Color color) => Container(
    margin: const EdgeInsets.only(left: 6),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: color.withOpacity(.14),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(text,
        style: TextStyle(
            fontSize: 10.5, fontWeight: FontWeight.w700, color: color)),
  );

  Widget _placePanel() {
    return Positioned(
      left: 16,
      right: _cardRight,
      width: _cardWidth,
      bottom: _cardBottom,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(color: Colors.black.withOpacity(.18), blurRadius: 18),
          ],
        ),
        child: Row(
          children: [
            const Icon(Icons.sensors_rounded, color: AppColors.primary),
            const SizedBox(width: 10),
            const Expanded(
              child: Text('Tap the map where the sensor is installed.',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            ),
            TextButton(
                onPressed: () => setState(() => _placingSensor = false),
                child: const Text('Cancel')),
          ],
        ),
      ),
    );
  }

  Widget _sensorCard(SensorNode n) {
    final m = n.soilMoisture;
    final color = n.isFresh ? moistureColor(m!) : AppColors.offline;
    return Positioned(
      left: 16,
      right: _cardRight,
      width: _cardWidth,
      bottom: _cardBottom,
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            BoxShadow(color: Colors.black.withOpacity(.18), blurRadius: 20),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: color.withOpacity(.18),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(Icons.sensors_rounded, color: color),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Flexible(
                          child: Text(n.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 17, fontWeight: FontWeight.bold)),
                        ),
                        if (n.simulated) _badge('SIMULATED', AppColors.moisture),
                        if (n.hasReading && !n.isFresh)
                          _badge('STALE', AppColors.attention),
                      ]),
                      const SizedBox(height: 2),
                      Text('ID: ${n.id}',
                          style: TextStyle(
                              fontSize: 11.5, color: Colors.grey.shade600)),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => setState(() => _selectedNode = null),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _infoItem(Icons.water_drop_outlined, 'Soil moisture',
                      m == null ? 'No readings yet' : '${m.toStringAsFixed(0)}%'),
                ),
                Expanded(
                  child: _infoItem(
                      Icons.thermostat_outlined,
                      'Temperature',
                      n.temperature == null
                          ? '—'
                          : '${n.temperature!.toStringAsFixed(0)}°C'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _infoItem(
                      Icons.cloud_outlined,
                      'Humidity',
                      n.humidity == null
                          ? '—'
                          : '${n.humidity!.toStringAsFixed(0)}%'),
                ),
                Expanded(
                  child: _infoItem(Icons.schedule_rounded, 'Updated', n.ageLabel),
                ),
              ],
            ),
            if (n.hasSoilChemistry) ...[
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: _infoItem(Icons.science_outlined, 'pH',
                      n.ph == null ? '—' : n.ph!.toStringAsFixed(1)),
                ),
                Expanded(
                  child: _infoItem(Icons.bolt_outlined, 'EC (salinity)',
                      n.ec == null ? '—' : '${n.ec!.round()} µS/cm'),
                ),
              ]),
              const SizedBox(height: 12),
              _infoItem(
                  Icons.grass_rounded,
                  'N · P · K (mg/kg)',
                  [n.nitrogen, n.phosphorus, n.potassium]
                      .map((v) => v == null ? '—' : v.round().toString())
                      .join(' · ')),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: n.id));
                    _toast('Sensor ID copied.');
                  },
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text('Copy ID'),
                ),
                const SizedBox(width: 8),
                TextButton.icon(
                  onPressed: () {
                    _hub.deleteNode(n.id);
                    setState(() => _selectedNode = null);
                  },
                  icon: const Icon(Icons.delete_outline_rounded,
                      size: 18, color: AppColors.critical),
                  label: const Text('Delete',
                      style: TextStyle(color: AppColors.critical)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _zoneCard(CompoundModel z) {
    final trees = _all.where((t) => z.contains(t.lat, t.lon)).length;
    return Positioned(
      left: 16,
      right: _cardRight,
      width: _cardWidth,
      bottom: _cardBottom,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            BoxShadow(color: Colors.black.withOpacity(.18), blurRadius: 20),
          ],
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 360),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.grid_view_rounded,
                        color: AppColors.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(z.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w700)),
                    ),
                    Text('${_fmtArea(z.areaSquareMeters)} · $trees trees',
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.textGrey)),
                    IconButton(
                      tooltip: 'Delete zone',
                      icon: const Icon(Icons.delete_outline_rounded,
                          size: 20, color: AppColors.critical),
                      onPressed: () {
                        _hub.deleteZone(z.id);
                        setState(() => _zone = null);
                      },
                    ),
                    IconButton(
                      onPressed: () => setState(() => _zone = null),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                ZoneAdviceView(key: ValueKey(z.id), zone: z),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _moistureLegend(double bottom) {
    return Positioned(
      left: _desktopLayout ? 64 : 16,
      bottom: bottom + 36,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(.94),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Soil moisture (estimated)',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Container(
              width: 170,
              height: 8,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                gradient: LinearGradient(colors: [
                  moistureColor(10),
                  moistureColor(30),
                  moistureColor(50),
                  moistureColor(80),
                ]),
              ),
            ),
            const SizedBox(height: 3),
            const SizedBox(
              width: 170,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Dry', style: TextStyle(fontSize: 10)),
                  Text('Wet', style: TextStyle(fontSize: 10)),
                ],
              ),
            ),
            const SizedBox(height: 3),
            const Text('Only within 300 m of a fresh sensor',
                style: TextStyle(fontSize: 10, color: AppColors.textGrey)),
          ],
        ),
      ),
    );
  }

  Widget _compoundBar() {
    final selected = _compound;
    return Row(
      children: [
        PopupMenuButton<String>(
          onSelected: (v) {
            if (v == '__draw__') {
              _startDrawing();
            } else if (v == '__all__') {
              _selectCompound(null);
            } else {
              _selectCompound(_data.compounds.firstWhere((c) => c.id == v));
            }
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: '__all__', child: Text('All compounds')),
            for (final c in _data.compounds)
              PopupMenuItem(
                  value: c.id,
                  child: Text('${c.name}  •  ${_fmtArea(c.areaSquareMeters)}')),
            const PopupMenuDivider(),
            const PopupMenuItem(
              value: '__draw__',
              child: Row(children: [
                Icon(Icons.draw_outlined, size: 20),
                SizedBox(width: 8),
                Text('Draw compound area'),
              ]),
            ),
          ],
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(color: Colors.black.withOpacity(.10), blurRadius: 8),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.holiday_village_outlined,
                    size: 18, color: AppColors.primary),
                const SizedBox(width: 8),
                Text(selected?.name ?? 'All compounds',
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600)),
                const Icon(Icons.arrow_drop_down_rounded),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        _zoneMenu(),
        if (selected != null) ...[
          const SizedBox(width: 8),
          Material(
            color: Colors.white,
            shape: const CircleBorder(),
            elevation: 2,
            child: IconButton(
              tooltip: 'Delete compound',
              icon: const Icon(Icons.delete_outline_rounded,
                  color: AppColors.critical),
              onPressed: _deleteSelectedCompound,
            ),
          ),
        ],
      ],
    );
  }

  Widget _filterChips() {
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: MapFilter.values.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final f = MapFilter.values[i];
          final on = f == _filter;
          return GestureDetector(
            onTap: () => _setFilter(f),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: on ? AppColors.primary : Colors.white,
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                      color: Colors.black.withOpacity(.10), blurRadius: 8),
                ],
              ),
              child: Row(
                children: [
                  Icon(f.icon,
                      size: 16, color: on ? Colors.white : AppColors.primary),
                  const SizedBox(width: 6),
                  Text(
                    f.label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: on ? Colors.white : AppColors.textDark,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _countPill() {
    final verifiedCount = _visible.where((t) => t.isVerifiedInventory).length;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(.92),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        _compound == null
            ? '$verifiedCount $kTreeCountLabel'
            : '$verifiedCount $kTreeCountLabel in ${_compound!.name}',
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _errorBanner(String msg) {
    return Positioned(
      left: 16,
      right: 16,
      bottom: 30,
      child: Material(
        borderRadius: BorderRadius.circular(14),
        color: AppColors.criticalBg,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Text(msg,
              style: const TextStyle(color: AppColors.critical, fontSize: 13)),
        ),
      ),
    );
  }

  Widget _detailsCard(MapTree t) {
    final canOpen = t.record != null;
    return Positioned(
      left: 16,
      right: _cardRight,
      width: _cardWidth,
      bottom: _cardBottom,
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withOpacity(.18),
                blurRadius: 20,
                offset: const Offset(0, -4)),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withOpacity(.12),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: const Icon(Icons.park_rounded,
                      color: AppColors.primary, size: 30),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Text('Tree ID: ${t.id}',
                          style: TextStyle(
                              fontSize: 12, color: Colors.grey.shade600)),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => _select(null),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _infoItem(
                    Icons.location_on_outlined,
                    'Location',
                    '${t.lat.toStringAsFixed(5)}, ${t.lon.toStringAsFixed(5)}',
                  ),
                ),
                Expanded(
                  child: _infoItem(
                      Icons.health_and_safety_outlined, 'Status', t.statusLabel),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _infoItem(Icons.water_drop_outlined, 'Irrigation',
                      t.irrigationLabel),
                ),
                Expanded(
                  child: _infoItem(Icons.sensors_outlined, 'Soil Moisture',
                      t.moistureLabel),
                ),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: canOpen ? () => _openDetails(t) : null,
                icon: const Icon(Icons.arrow_forward_rounded),
                label: Text(canOpen
                    ? 'View Tree Details'
                    : 'No sensor linked to this tree yet'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _infoItem(IconData icon, String title, String value) {
    return Row(
      children: [
        Icon(icon, size: 19, color: AppColors.primary),
        const SizedBox(width: 7),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
              const SizedBox(height: 2),
              Text(value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ],
    );
  }
}

/// دبوس على شكل نقطة مقلوبة: لون الحالة، إطار أبيض، وش أبيض للأيقونة،
/// وضل خفيف تحت السن.
class _PinPainter extends CustomPainter {
  final Color color;
  const _PinPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final r = w / 2 - 1.5;
    final c = Offset(w / 2, r + 1.5);

    // الضل على الأرض
    canvas.drawOval(
      Rect.fromCenter(
          center: Offset(w / 2, h - 1.5), width: w * 0.5, height: 4),
      Paint()
        ..color = Colors.black.withOpacity(.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5),
    );

    // دايرة من فوق + سن لتحت. ui.Path لأن latlong2 فيها Path تاني بنفس الاسم.
    final tip = Offset(w / 2, h - 3);
    final body = ui.Path()
      ..moveTo(tip.dx, tip.dy)
      ..quadraticBezierTo(c.dx - r * 1.05, c.dy + r * 0.75, c.dx - r, c.dy)
      ..arcToPoint(Offset(c.dx + r, c.dy),
          radius: Radius.circular(r), clockwise: true)
      ..quadraticBezierTo(c.dx + r * 1.05, c.dy + r * 0.75, tip.dx, tip.dy)
      ..close();
    canvas.drawShadow(body, Colors.black, 3, false);
    canvas.drawPath(body, Paint()..color = color);
    canvas.drawPath(
        body,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
    canvas.drawCircle(c, r * 0.64, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_PinPainter old) => old.color != color;
}