import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;

/// قراءة واحدة من سينسور في لحظة معيّنة (سجل القراءات، عشان الرسم البياني).
///   users/{uid}/sensor_readings/{auto-id}
///
/// الـ ESP32 بيكتب سطر زي ده مع كل قراءة (بالإضافة لتحديث sensor_nodes/{id}):
///   nodeId, soilMoisture, temperature, humidity, at (Timestamp)
class SensorReading {
  final String id;
  final String nodeId;
  final double? soilMoisture;
  final double? temperature;
  final double? humidity;
  final DateTime at;

  /// true = من المحاكي.
  final bool simulated;

  const SensorReading({
    required this.id,
    required this.nodeId,
    required this.at,
    this.soilMoisture,
    this.temperature,
    this.humidity,
    this.simulated = false,
  });

  factory SensorReading.fromJson(String id, Map<String, dynamic> j) =>
      SensorReading(
        id: id,
        nodeId: (j['nodeId'] as String?) ?? '',
        soilMoisture: _num(j['soilMoisture']),
        temperature: _num(j['temperature']),
        humidity: _num(j['humidity']),
        at: _time(j['at']) ?? DateTime.now(),
        simulated: (j['simulated'] as bool?) ?? false,
      );

  static double? _num(dynamic v) => v is num ? v.toDouble() : null;

  static DateTime? _time(dynamic v) {
    if (v is Timestamp) return v.toDate();
    if (v is String) return DateTime.tryParse(v);
    if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
    return null;
  }
}