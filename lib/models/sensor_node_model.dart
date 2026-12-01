import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;

/// سينسور مركّب في مكان معين (مش لازم يكون على شجرة بعينها).
/// الـ ESP32 بيكتب القراءات في نفس الـ document (users/{uid}/sensor_nodes/{id})،
/// والتطبيق بيقراها.
///
/// الحقول اللي الـ ESP32 بيكتبها:
///   soilMoisture (رقم %), temperature (°C), humidity (%), updatedAt (Timestamp)
class SensorNode {
  /// بعد المدة دي من غير قراءة جديدة، السينسور بيتعتبر "قديم" ومش بنستخدمه في التقدير.
  static const Duration staleAfter = Duration(hours: 3);

  final String id;
  final String name;
  final double lat;
  final double lon;
  final double? soilMoisture;
  final double? temperature;
  final double? humidity;
  final DateTime? updatedAt;

  /// قياسات سينسور الـ 7-in-1 (null لو السينسور تحليلي قديم أو القراية فشلت).
  final double? ec; // µS/cm
  final double? ph;
  final double? nitrogen; // mg/kg
  final double? phosphorus; // mg/kg
  final double? potassium; // mg/kg

  bool get hasSoilChemistry => ph != null || ec != null;

  /// true = القراءة جاية من المحاكي مش من حساس حقيقي.
  final bool simulated;

  const SensorNode({
    required this.id,
    required this.name,
    required this.lat,
    required this.lon,
    this.soilMoisture,
    this.temperature,
    this.humidity,
    this.updatedAt,
    this.simulated = false,
    this.ec,
    this.ph,
    this.nitrogen,
    this.phosphorus,
    this.potassium,
  });

  bool get hasReading => soilMoisture != null && updatedAt != null;

  Duration? get age =>
      updatedAt == null ? null : DateTime.now().difference(updatedAt!);

  /// عنده قراءة حديثة؟
  bool get isFresh {
    final a = age;
    return hasReading && a != null && a < staleAfter;
  }

  String get ageLabel {
    final a = age;
    if (a == null) return 'No readings yet';
    if (a.inSeconds < 60) return 'just now';
    if (a.inMinutes < 60) return '${a.inMinutes} min ago';
    if (a.inHours < 48) return '${a.inHours} h ago';
    return '${a.inDays} d ago';
  }

  /// بيانات الإنشاء (من غير قراءات).
  Map<String, dynamic> toJson() => {
    'name': name,
    'lat': lat,
    'lon': lon,
    'simulated': simulated,
  };

  factory SensorNode.fromJson(String id, Map<String, dynamic> j) => SensorNode(
    id: id,
    name: (j['name'] as String?) ?? id,
    lat: (j['lat'] as num).toDouble(),
    lon: (j['lon'] as num).toDouble(),
    soilMoisture: _num(j['soilMoisture']),
    temperature: _num(j['temperature']),
    humidity: _num(j['humidity']),
    updatedAt: _time(j['updatedAt']),
    simulated: (j['simulated'] as bool?) ?? false,
    ec: _num(j['ec']),
    ph: _num(j['ph']),
    nitrogen: _num(j['nitrogen']),
    phosphorus: _num(j['phosphorus']),
    potassium: _num(j['potassium']),
  );

  static double? _num(dynamic v) => v is num ? v.toDouble() : null;

  static DateTime? _time(dynamic v) {
    if (v is Timestamp) return v.toDate();
    if (v is String) return DateTime.tryParse(v);
    if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
    return null;
  }
}