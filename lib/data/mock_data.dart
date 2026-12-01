import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../models/compound_model.dart';
import 'default_compounds.dart';
import 'irrigation_hub.dart';
import 'water_ops.dart';
import '../models/tree_model.dart';
import '../models/sensor_model.dart';
import '../models/alert_model.dart';
import '../models/irrigation_model.dart';

/// دور الموظف (مخزّن في users/{uid}.role).
///   manager     كل حاجة + أدوار الموظفين + المحاكي
///   supervisor  يرسم ويضيف ويحذف ويطلب ري
///   technician  يقرا بس
enum StaffRole { manager, supervisor, technician }

extension StaffRoleX on StaffRole {
  String get label {
    switch (this) {
      case StaffRole.manager:
        return 'Manager';
      case StaffRole.supervisor:
        return 'Supervisor';
      case StaffRole.technician:
        return 'Technician';
    }
  }
}

/// مصدر الداتا الموحّد للتطبيق كله.
///
/// دلوقتي كله mock في الذاكرة. لما الـ backend يجهز نستبدل الـ lists
/// دي بـ API calls (GET /trees, GET /trees/{id}/sensors ...) من غير ما
/// نلمس أي شاشة، لأن الشاشات بتكلّم AppData بس.
///
/// ملحوظة للـ Backend: قيم الحساسات (soilMoisture, temperature...) موجودة
/// حاليًا على TreeModel وعلى SensorModel. وقت الربط الحقيقي الأفضل تفضل في
/// SensorModel بس، والشجرة تقرأها منها.
///
/// ملحوظة عن imageUrl: دلوقتي صور شجر حقيقية بنفس النوع (زيتون/ليمون/
/// برتقال/تين/تفاح/نخيل) من Pexels (images.pexels.com) — مصدر CORS-safe
/// وموثّق رسميًا إنه بيدعم الطلب من المتصفح مباشرة. دي مش صور الشجرة
/// الحقيقية بتاعة المستخدم، ده مؤقت لحد ما يبقى فيه رفع صور فعلي لكل شجرة.
class AppData extends ChangeNotifier {
  AppData._internal();
  static final AppData instance = AppData._internal();

  static final DateTime _now = DateTime.now();
  static DateTime _ago(Duration d) => _now.subtract(d);

  /// آخر مرة الأجهزة بعتت قراءات.

  // ───────────────────────── Trees ─────────────────────────
  /// الأشجار بتيجي من Firestore (trees، مشتركة للشركة كلها) ومن assets/data/tree_data.json.
  final List<TreeModel> trees = [];

  // ───────────────────────── Firestore ─────────────────────────
  // الداتا مشتركة لكل الموظفين (مش نسخة لكل مستخدم):
  //   trees, compounds, settings/irrigation_control   ← مشتركة
  //   users/{uid}                                     ← ملف الموظف ودوره
  //   users/{uid}/private/settings, .../alerts        ← إعداداته الشخصية
  String? _uid;

  FirebaseFirestore get _db => FirebaseFirestore.instance;

  /// ملف الموظف (الاسم والإيميل والدور).
  DocumentReference<Map<String, dynamic>> get _staffDoc =>
      _db.collection('users').doc(_uid);

  /// إعدادات المستخدم الشخصية.
  CollectionReference<Map<String, dynamic>> get _privateCol =>
      _staffDoc.collection('private');

  CollectionReference<Map<String, dynamic>> get _col => _db.collection('trees');

  // ───────────────────────── الدور والصلاحيات ─────────────────────────
  StaffRole role = StaffRole.technician;
  String staffName = '';

  /// وضع الداتا التجريبية (Firestore مش متاح): مفيش سيرفر، فالتعديل محلي ومسموح.
  bool _offlineDemo = false;

  /// يقدر يضيف ويعدّل ويحذف ويطلب ري (manager أو supervisor).
  bool get canEdit => _offlineDemo || role != StaffRole.technician;
  bool get isManager => role == StaffRole.manager;

  /// رسالة للمستخدم (الـ RootShell بيعرضها SnackBar)، زي "مش مسموح لدورك".
  final ValueNotifier<String?> notice = ValueNotifier(null);

  void showNotice(String message) {
    notice.value = null; // عشان نفس الرسالة تتعرض تاني لو اتكررت
    notice.value = message;
  }

  /// بترجع false (وبتعرض رسالة) لو الدور مايسمحش بالتعديل.
  bool requireEdit(String action) {
    if (canEdit) return true;
    showNotice('Only managers and supervisors can $action.');
    return false;
  }

  /// بترجع false (وبتعرض رسالة) لو المستخدم مش manager.
  bool requireManager(String action) {
    if (isManager) return true;
    showNotice('Only managers can $action.');
    return false;
  }

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _roleSub;

  /// الاسم والتليفون من شاشة التسجيل، بيتحفظوا أول مرة الملف يتعمل.
  String? _pendingName;
  String? _pendingPhone;

  void setPendingProfile({String? name, String? phone}) {
    _pendingName = name;
    _pendingPhone = phone;
  }

  void _applyRole(Map<String, dynamic>? data) {
    final r = data?['role'];
    role = StaffRole.values.asNameMap()[r] ?? StaffRole.technician;
    staffName = (data?['name'] as String?) ?? '';
  }

  /// أول login: بيعمل ملف الموظف (technician)، وبعدين بيسمع لأي تغيير في دوره.
  Future<void> _ensureProfile() async {
    await _roleSub?.cancel();
    _roleSub = null;
    final snap = await _staffDoc.get().timeout(const Duration(seconds: 8));
    if (!snap.exists) {
      final u = FirebaseAuth.instance.currentUser;
      final data = <String, dynamic>{
        'name': (_pendingName ?? u?.displayName ?? '').trim(),
        'email': u?.email,
        'phone': (_pendingPhone ?? u?.phoneNumber ?? '').trim(),
        'role': 'technician',
        'createdAt': FieldValue.serverTimestamp(),
      };
      await _staffDoc.set(data);
      _applyRole(data);
    } else {
      _applyRole(snap.data());
    }
    _pendingName = _pendingPhone = null;
    _roleSub = _staffDoc.snapshots().listen((s) {
      final before = role;
      _applyRole(s.data());
      if (before != role) {
        IrrigationHub.instance.onRoleChanged();
        notifyListeners();
      }
    }, onError: (e) => debugPrint('Profile listen error: $e'));
  }

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _sub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _profileSub;

  bool pushNotifications = true;
  bool emailAlerts = false;
  bool darkMode = false;
  bool useImperialUnits = false;

  DocumentReference<Map<String, dynamic>> get _profileDoc =>
      _privateCol.doc('settings');

  /// true لو Firestore شغال. لو false بنشتغل على الداتا التجريبية في الذاكرة.
  bool cloudReady = false;

  /// ليه اشتغلنا offline (لو حصل): بيظهر للمستخدم عشان يعرف يصلّحه.
  String? cloudError;

  /// الأشجار التجريبية الـ 6 بتتحط لأي مستخدم جديد أول مرة بس.
  /// خليها false لو عايز المستخدم الجديد يبدأ فاضي.
  static const bool seedDemoForNewUsers = false;

  List<TreeModel>? _demoSeed;

  static const IrrigationModel _defaultIrrigation = IrrigationModel(
    isOn: true,
    mode: IrrigationMode.auto,
    durationMinutes: 15,
    waterUsagePercent: 68,
    scheduleTimes: ['6:00 AM', '6:00 PM'],
  );

  /// بتتنده بعد أي دخول ناجح (Login / Register / Google / فتح التطبيق وهو داخل).
  /// لو الـ Rules الجديدة مش منشورة، أو Firestore مش متاح، بنشتغل على داتا تجريبية في الذاكرة.
  Future<void> bind(String uid) async {
    _demoSeed ??= List.of(trees); // لسه قبل أي مسح
    await _cancelListeners();
    _uid = uid;
    cloudReady = false;
    _offlineDemo = false;
    cloudError = null;
    try {
      await _ensureProfile();
      final first = await _col.get().timeout(const Duration(seconds: 8));
      if (first.docs.isEmpty &&
          seedDemoForNewUsers &&
          role != StaffRole.technician) {
        trees
          ..clear()
          ..addAll(_demoSeed!);
        await _seedDemoTrees();
        _onTreesChanged();
      } else {
        _applyDocs(first.docs);
      }
      cloudReady = true;
      _sub = _col.snapshots().listen(
            (snap) => _applyDocs(snap.docs),
        onError: (e) => debugPrint('Firestore listen error: $e'),
      );
    } catch (e) {
      cloudReady = false;
      _offlineDemo = true;
      trees
        ..clear()
        ..addAll(_demoSeed!);
      _onTreesChanged();
      debugPrint('Firestore unavailable, using in-memory demo data: $e');
      final code = e is FirebaseException ? e.code : null;
      cloudError = code == 'permission-denied'
          ? 'Firestore refused access. Publish firebase/firestore.rules in the Firebase console (Firestore → Rules → Publish), then reload.'
          : code == null
              ? 'Could not reach Firestore (${e.runtimeType}). Check the internet connection, then reload.'
              : 'Firestore error: $code. Check the project setup, then reload.';
      showNotice('Offline demo mode: $cloudError');
      compounds
        ..clear()
        ..addAll(kReadyCompounds);
    }
    if (cloudReady) {
      await _initIrrigation();
      await _initProfile();
      await _initAlertState();
      await _initCompounds();
      // الري والـ GIS (سينسورات، مناطق، سجل الري)
      IrrigationHub.instance.removeListener(_relayHub);
      IrrigationHub.instance
        ..canEditFn = (() => canEdit)
        ..isManagerFn = (() => isManager)
        ..onNotice = showNotice;
      await IrrigationHub.instance.bind(uid);
      // Smart irrigation = شغّال + وضع Auto → الـ hub يروي لوحده لما منطقة تجف
      IrrigationHub.instance.autoEnabled =
          () => irrigation.isOn && irrigation.mode == IrrigationMode.auto;
      IrrigationHub.instance.addListener(_relayHub);
      // المرحلة 2: المحابس والمواسير وجدول الري
      await WaterOps.instance.bind(uid);
      WaterOps.instance.removeListener(_relayHub);
      WaterOps.instance.addListener(_relayHub);
    }
    notifyListeners();
  }

  /// بتتنده عند تسجيل الخروج: بتقفل الاتصال وبتفضّي بيانات المستخدم من الذاكرة.
  Future<void> unbind() async {
    IrrigationHub.instance.removeListener(_relayHub);
    IrrigationHub.instance
      ..autoEnabled = null
      ..canEditFn = null
      ..isManagerFn = null
      ..onNotice = null;
    await IrrigationHub.instance.unbind();
    WaterOps.instance.removeListener(_relayHub);
    await WaterOps.instance.unbind();
    await _cancelListeners();
    await _profileSub?.cancel();
    _profileSub = null;
    await _roleSub?.cancel();
    _roleSub = null;
    role = StaffRole.technician;
    staffName = '';
    _offlineDemo = false;
    _uid = null;
    cloudReady = false;
    trees.clear();
    compounds.clear();
    selectedCompoundId = null;
    _readAlertIds.clear();
    _firstSeen.clear();
    irrigation = _defaultIrrigation;
    pushNotifications = true;
    emailAlerts = false;
    darkMode = false;
    useImperialUnits = false;
    _onTreesChanged();
    notifyListeners();
  }

  void _relayHub() => notifyListeners();

  /// استهلاك المية النهارده كنسبة من الهدف اليومي (من سجل الري الحقيقي).
  double get waterUsedTodayPercent => IrrigationHub.instance.percentToday;

  Future<void> _cancelListeners() async {
    await _sub?.cancel();
    await _irrSub?.cancel();
    await _alertSub?.cancel();
    await _compSub?.cancel();
    _sub = _irrSub = _alertSub = _compSub = null;
  }

  Future<void> _initProfile() async {
    try {
      final snap = await _profileDoc.get();
      if (!snap.exists) {
        await _profileDoc.set({
          'pushNotifications': pushNotifications,
          'emailAlerts': emailAlerts,
          'darkMode': darkMode,
          'units': 'metric',
        });
      }
      void load(Map<String, dynamic>? value) {
        if (value == null) return;
        pushNotifications = value['pushNotifications'] as bool? ?? true;
        emailAlerts = value['emailAlerts'] as bool? ?? false;
        darkMode = value['darkMode'] as bool? ?? false;
        useImperialUnits = value['units'] == 'imperial';
      }
      load(snap.data());
      _profileSub = _profileDoc.snapshots().listen((s) { load(s.data()); notifyListeners(); });
    } catch (e) {
      debugPrint('Profile settings unavailable: $e');
    }
  }

  void saveProfileSettings({bool? push, bool? email, bool? dark, bool? imperial}) {
    if (push != null) pushNotifications = push;
    if (email != null) emailAlerts = email;
    if (dark != null) darkMode = dark;
    if (imperial != null) useImperialUnits = imperial;
    notifyListeners();
    if (cloudReady) _write(() => _profileDoc.set({
      'pushNotifications': pushNotifications,
      'emailAlerts': emailAlerts,
      'darkMode': darkMode,
      'units': useImperialUnits ? 'imperial' : 'metric',
    }, SetOptions(merge: true)));
  }

  Future<void> _seedDemoTrees() async {
    final batch = FirebaseFirestore.instance.batch();
    for (final t in trees) {
      batch.set(_col.doc(t.id), t.toJson());
    }
    await batch.commit();
  }

  void _applyDocs(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) {
    final list = <TreeModel>[];
    for (final d in docs) {
      try {
        list.add(TreeModel.fromJson({...d.data(), 'id': d.id}));
      } catch (e) {
        debugPrint('Skipping malformed tree ${d.id}: $e');
      }
    }
    trees
      ..clear()
      ..addAll(list);
    _onTreesChanged();
    notifyListeners();
  }

  Future<void> _write(Future<void> Function() op) async {
    try {
      await op();
    } catch (e) {
      debugPrint('Firestore write failed: $e');
      if (e is FirebaseException && e.code == 'permission-denied') {
        showNotice('Your role (${role.label}) is not allowed to do this.');
      }
    }
  }

  TreeModel treeById(String id) => trees.firstWhere((t) => t.id == id);

  /// CRUD boundary for the UI. FirebaseRepository will implement the same
  /// operations later; screens must never mutate [trees] directly.
  void addTree(TreeModel tree) {
    if (!requireEdit('add trees')) return;
    if (cloudReady) {
      _write(() => _col.doc(tree.id).set(tree.toJson()));
      return; // الـ snapshot listener هو اللي بيحدّث الـ UI
    }
    trees.add(tree);
    _onTreesChanged();
    notifyListeners();
  }

  void updateTree(TreeModel updated) {
    if (!requireEdit('edit trees')) return;
    if (cloudReady) {
      _write(() => _col.doc(updated.id).set(updated.toJson()));
      return;
    }
    final index = trees.indexWhere((tree) => tree.id == updated.id);
    if (index == -1) return;
    trees[index] = updated;
    _onTreesChanged();
    notifyListeners();
  }

  void deleteTree(String id) {
    if (!requireEdit('delete trees')) return;
    if (cloudReady) {
      _write(() => _col.doc(id).delete());
      notifyListeners();
      return;
    }
    trees.removeWhere((tree) => tree.id == id);
    _onTreesChanged();
    notifyListeners();
  }

  int countByStatus(TreeStatus s) => trees.where((t) => t.status == s).length;
  int get healthyCount => countByStatus(TreeStatus.healthy);
  int get attentionCount => countByStatus(TreeStatus.attention);
  int get criticalCount => countByStatus(TreeStatus.critical);
  int get offlineCount => countByStatus(TreeStatus.offline);
  bool get hasDemoTrees => trees.any((tree) => RegExp(r'^t[1-6]$').hasMatch(tree.id));

  /// الأشجار مرتبة بالأولوية (Critical الأول) — للـ Home.
  List<TreeModel> get treesByPriority {
    const order = {
      TreeStatus.critical: 0,
      TreeStatus.attention: 1,
      TreeStatus.offline: 2,
      TreeStatus.healthy: 3,
    };
    final list = [...trees];
    list.sort((a, b) => order[a.status]!.compareTo(order[b.status]!));
    return list;
  }

  // ───────────────────────── Sensors (مربوطة بالشجرة) ─────────────────────────
  /// كل شجرة أونلاين ليها 4 حساسات. الشجرة الـ offline مالهاش قراءات.
  late List<SensorModel> sensors = _sensorsFromTrees();

  List<SensorModel> _sensorsFromTrees() => [
    for (final t in trees)
      if (t.sensorOnline && t.status != TreeStatus.offline)
        ..._buildSensorsFor(t),
  ];

  void _rebuildSensors() => sensors = _sensorsFromTrees();

  void _onTreesChanged() {
    _rebuildSensors();
    _rebuildAlerts();
  }

  List<SensorModel> _buildSensorsFor(TreeModel t) {
    SensorModel make(SensorType type, double value, List<double> history) =>
        SensorModel(
          id: '${t.id}-${type.name}',
          treeId: t.id,
          type: type,
          value: value,
          status: _statusFor(type, value),
          history: history,
          updatedAt: DateTime.now(),
        );

    return [
      make(SensorType.soilMoisture, t.soilMoisture, t.moistureHistory),
      make(SensorType.temperature, t.temperature,
          _series(t.temperature, 0.4)),
      make(SensorType.humidity, t.humidity, _series(t.humidity, 0.6)),
      make(SensorType.waterLevel, t.waterLevel, _series(t.waterLevel, -1.0)),
    ];
  }

  /// سلسلة 7 قراءات بتنتهي عند [value] (mock فقط).
  static List<double> _series(double value, double stepPerReading) =>
      List.generate(7, (i) => value - (6 - i) * stepPerReading);

  static SensorStatus _statusFor(SensorType type, double v) {
    switch (type) {
      case SensorType.soilMoisture:
        return v < 35 ? SensorStatus.low : SensorStatus.normal;
      case SensorType.temperature:
        return v > 30 ? SensorStatus.high : SensorStatus.normal;
      case SensorType.humidity:
        return v < 35 ? SensorStatus.low : SensorStatus.normal;
      case SensorType.waterLevel:
        return v < 30 ? SensorStatus.low : SensorStatus.normal;
    }
  }

  SensorModel sensorById(String id) => sensors.firstWhere((s) => s.id == id);

  List<SensorModel> sensorsForTree(String treeId) =>
      sensors.where((s) => s.treeId == treeId).toList();

  SensorModel? sensorOf(String treeId, SensorType type) {
    for (final s in sensors) {
      if (s.treeId == treeId && s.type == type) return s;
    }
    return null;
  }

  /// متوسط كل نوع حساس على مستوى الحديقة — بيتحسب من الحساسات الفعلية.
  GardenSensorSummary gardenSensor(SensorType type) {
    final list = sensors.where((s) => s.type == type).toList();
    final avg = list.isEmpty
        ? 0.0
        : list.map((s) => s.value).reduce((a, b) => a + b) / list.length;
    final history = list.isEmpty
        ? <double>[]
        : List.generate(
      7,
          (i) =>
      list.map((s) => s.history[i]).reduce((a, b) => a + b) /
          list.length,
    );
    return GardenSensorSummary(
      type: type,
      average: avg,
      status: _statusFor(type, avg),
      history: history,
      sensors: list,
    );
  }

  List<GardenSensorSummary> get gardenSensors =>
      SensorType.values.map(gardenSensor).toList();

  // ───────────────────────── Alerts (بتتولّد من حالة الأشجار) ─────────────────────────
  /// الحدود اللي بتحدد التنبيه. (نفس حدود _statusFor للحساسات)
  static const double soilCritical = 20;
  static const double soilLow = 35;
  static const double tempHigh = 30;
  static const double tempExtreme = 38;
  static const double waterLow = 30;

  /// التنبيهات اللي المستخدم قرأها (بتتخزن في Firestore: settings/alerts).
  final Set<String> _readAlertIds = {};

  /// أول مرة التنبيه ظهر فيها (للجلسة الحالية).
  final Map<String, DateTime> _firstSeen = {};

  late List<AlertModel> _alerts = _buildAlerts();

  List<AlertModel> get alerts => _alerts;

  List<AlertModel> get unreadAlerts =>
      _alerts.where((a) => !a.isRead).toList();

  List<AlertModel> alertsForTree(String treeId) =>
      _alerts.where((a) => a.treeId == treeId).toList();

  void markAlertRead(String id) {
    if (!_readAlertIds.add(id)) return;
    _alerts = _buildAlerts();
    notifyListeners();
    _persistRead();
  }

  /// بتتنده كل ما الأشجار تتغير: التنبيه اللي اتحل بيختفي لوحده.
  void _rebuildAlerts() {
    final before = _readAlertIds.length;
    _alerts = _buildAlerts();
    if (_readAlertIds.length != before) _persistRead();
  }

  List<AlertModel> _buildAlerts() {
    final list = <AlertModel>[];
    final now = DateTime.now();

    AlertModel make(TreeModel t, String kind, String title, String message,
        AlertSeverity severity) {
      final id = '${t.id}:$kind';
      return AlertModel(
        id: id,
        treeId: t.id,
        treeName: t.name,
        title: title,
        message: message,
        severity: severity,
        createdAt: _firstSeen.putIfAbsent(id, () => now),
        isRead: _readAlertIds.contains(id),
      );
    }

    for (final t in trees) {
      // شجرة جرد (اتضافت بالخريطة / GPS / CSV) ومالهاش سينسور: مش "عطل"،
      // فما نطلعلهاش تنبيه Offline (وإلا استيراد 200 شجرة = 200 تنبيه).
      if (t.isSurveyed && !t.sensorOnline) continue;
      if (!t.sensorOnline || t.status == TreeStatus.offline) {
        list.add(make(t, 'offline', 'Sensor Offline',
            'No readings are being received from this tree.',
            AlertSeverity.info));
        continue;
      }
      final moisture = t.soilMoisture.toStringAsFixed(0);
      if (t.soilMoisture < soilCritical) {
        list.add(make(t, 'moisture', 'Critical Moisture Level',
            'Soil moisture critically low at $moisture%. Immediate action needed.',
            AlertSeverity.critical));
      } else if (t.soilMoisture < soilLow) {
        list.add(make(t, 'moisture', 'Low Soil Moisture',
            'Soil moisture dropped to $moisture%. Consider watering soon.',
            AlertSeverity.attention));
      }
      final temp = t.temperature.toStringAsFixed(0);
      if (t.temperature > tempExtreme) {
        list.add(make(t, 'temp', 'Extreme Temperature',
            'Temperature reached $temp°C. The tree may be at risk.',
            AlertSeverity.critical));
      } else if (t.temperature > tempHigh) {
        list.add(make(t, 'temp', 'High Temperature',
            'Temperature reached $temp°C, above the safe range.',
            AlertSeverity.attention));
      }
      if (t.waterLevel < waterLow) {
        list.add(make(t, 'water', 'Low Water Level',
            'Water level is ${t.waterLevel.toStringAsFixed(0)}%. Refill soon.',
            AlertSeverity.attention));
      }
    }

    // اللي اتحل: يتشال من المقروء ومن وقت الظهور
    final activeIds = list.map((a) => a.id).toSet();
    _readAlertIds.removeWhere((id) => !activeIds.contains(id));
    _firstSeen.removeWhere((id, _) => !activeIds.contains(id));

    list.sort((a, b) {
      final bySeverity = a.severity.index.compareTo(b.severity.index);
      return bySeverity != 0 ? bySeverity : b.createdAt.compareTo(a.createdAt);
    });
    return list;
  }

  DocumentReference<Map<String, dynamic>> get _alertStateDoc =>
      _privateCol.doc('alerts');

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _alertSub;

  Future<void> _initAlertState() async {
    try {
      final snap = await _alertStateDoc.get();
      _loadReadIds(snap.data());
      _alertSub = _alertStateDoc.snapshots().listen((s) {
        _loadReadIds(s.data());
        _alerts = _buildAlerts();
        notifyListeners();
      });
      _rebuildAlerts();
      notifyListeners();
    } catch (e) {
      debugPrint('Alert read-state unavailable: $e');
    }
  }

  void _loadReadIds(Map<String, dynamic>? data) {
    final ids = (data?['readIds'] as List?)?.cast<String>() ?? const <String>[];
    _readAlertIds
      ..clear()
      ..addAll(ids);
  }

  void _persistRead() {
    if (!cloudReady) return;
    _write(() => _alertStateDoc.set({'readIds': _readAlertIds.toList()}));
  }

  // ───────────────────────── Irrigation ─────────────────────────
  IrrigationModel irrigation = const IrrigationModel(
    isOn: true,
    mode: IrrigationMode.auto,
    durationMinutes: 15,
    waterUsagePercent: 68,
    scheduleTimes: ['6:00 AM', '6:00 PM'],
  );

  /// وضع الري (تشغيل/إيقاف، Auto/Manual، المدة): مشترك للشركة كلها.
  DocumentReference<Map<String, dynamic>> get _irrDoc =>
      _db.collection('settings').doc('irrigation_control');

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _irrSub;

  /// أول مرة بيرفع الإعدادات الافتراضية، وبعدها بيسمع لأي تغيير.
  Future<void> _initIrrigation() async {
    try {
      final snap = await _irrDoc.get();
      if (snap.exists && snap.data() != null) {
        irrigation = IrrigationModel.fromJson(snap.data()!);
      } else if (canEdit) {
        await _irrDoc.set(irrigation.toJson());
      }
      _irrSub = _irrDoc.snapshots().listen((s) {
        final data = s.data();
        if (data == null) return;
        irrigation = IrrigationModel.fromJson(data);
        notifyListeners();
      });
      notifyListeners();
    } catch (e) {
      debugPrint('Irrigation sync unavailable: $e');
    }
  }

  /// بيحدّث الحالة فوراً، وبيكتبها في Firestore (الـ ESP32 هيقرا من نفس المكان).
  void _setIrrigation(IrrigationModel next) {
    if (!requireEdit('change irrigation settings')) return;
    irrigation = next;
    notifyListeners();
    IrrigationHub.instance.evaluateAuto();
    if (cloudReady) {
      _write(() => _irrDoc.set({
        ...next.toJson(),
        'updatedAt': FieldValue.serverTimestamp(),
      }));
    }
  }

  void toggleIrrigation() =>
      _setIrrigation(irrigation.copyWith(isOn: !irrigation.isOn));

  void setIrrigationMode(IrrigationMode mode) =>
      _setIrrigation(irrigation.copyWith(mode: mode));

  void setIrrigationDuration(int minutes) =>
      _setIrrigation(irrigation.copyWith(durationMinutes: minutes));

  // ───────────────────────── User ─────────────────────────
  String get userName {
    if (staffName.trim().isNotEmpty) return staffName.trim().split(' ').first;
    final u = FirebaseAuth.instance.currentUser;
    final n = u?.displayName?.trim() ?? '';
    if (n.isNotEmpty) return n.split(' ').first;
    return u?.email?.split('@').first ?? 'Guest';
  }

  String? get userEmail => FirebaseAuth.instance.currentUser?.email;

  // ───────────────────────── Compounds ─────────────────────────
  final List<CompoundModel> compounds = [];

  /// الكمبوند المختار في الخريطة. null = لسه ما اتحددش، '' = "كل الكمبوندات".
  /// محفوظ هنا عشان يفضل لما تتنقل بين التابات.
  String? selectedCompoundId;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _compSub;

  CollectionReference<Map<String, dynamic>> get _compCol =>
      _db.collection('compounds');

  Future<void> _initCompounds() async {
    try {
      var snap = await _compCol.get();
      // الكمبوند الافتراضي: بيتعمل مرة واحدة بس، ومن حد عنده صلاحية
      if (canEdit && !snap.docs.any((d) => d.id == kDefaultCompoundId)) {
        await _compCol.doc(kDefaultCompoundId).set(kMadinatyStudy.toJson());
        snap = await _compCol.get();
      }
      final metaDoc = _db.collection('settings').doc('meta');
      final meta = await metaDoc.get();
      final seeded = (meta.data()?['compoundsSeeded'] as bool?) ?? false;

      if (!seeded && canEdit && snap.docs.length <= 1) {
        // أول مرة: الكمبوندات الجاهزة (اتولّدت من بيانات الأشجار الفعلية)
        final batch = FirebaseFirestore.instance.batch();
        for (final c in kReadyCompounds) {
          batch.set(_compCol.doc(c.id), c.toJson());
        }
        batch.set(metaDoc, {'compoundsSeeded': true}, SetOptions(merge: true));
        await batch.commit();
        compounds
          ..clear()
          ..addAll(kReadyCompounds);
        notifyListeners();
      } else {
        if (!seeded && canEdit) {
          await metaDoc.set({'compoundsSeeded': true}, SetOptions(merge: true));
        }
        _applyCompounds(snap.docs);
      }
      _compSub = _compCol
          .snapshots()
          .listen((s) => _applyCompounds(s.docs));
    } catch (e) {
      debugPrint('Compounds unavailable: $e');
    }
  }

  void _applyCompounds(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) {
    final list = <CompoundModel>[];
    for (final d in docs) {
      try {
        list.add(CompoundModel.fromJson(d.id, d.data()));
      } catch (e) {
        debugPrint('Skipping malformed compound ${d.id}: $e');
      }
    }
    list.sort((a, b) => a.name.compareTo(b.name));
    compounds
      ..clear()
      ..addAll(list);
    notifyListeners();
  }

  void addCompound(CompoundModel c) {
    if (!requireEdit('add areas')) return;
    // نضيفه في الذاكرة فوراً (الـ UI يشوفه علطول)، والـ snapshot هيأكّد بعدين.
    compounds.add(c);
    notifyListeners();
    if (cloudReady) _write(() => _compCol.doc(c.id).set(c.toJson()));
  }

  void deleteCompound(String id) {
    if (!requireEdit('delete areas')) return;
    compounds.removeWhere((c) => c.id == id);
    notifyListeners();
    if (cloudReady) _write(() => _compCol.doc(id).delete());
  }

  /// الكمبوند اللي الموقع ده جواه (أول واحد يطابق)، أو null.
  CompoundModel? compoundFor(double lat, double lon) {
    for (final c in compounds) {
      if (c.contains(lat, lon)) return c;
    }
    return null;
  }
}