enum SensorType { soilMoisture, temperature, humidity, waterLevel }

enum SensorStatus { normal, low, high }

extension SensorTypeX on SensorType {
  String get label {
    switch (this) {
      case SensorType.soilMoisture:
        return 'Soil Moisture';
      case SensorType.temperature:
        return 'Temperature';
      case SensorType.humidity:
        return 'Humidity';
      case SensorType.waterLevel:
        return 'Water Level';
    }
  }

  String get unit => this == SensorType.temperature ? '°C' : '%';
}

extension SensorStatusX on SensorStatus {
  String get label {
    switch (this) {
      case SensorStatus.normal:
        return 'Normal';
      case SensorStatus.low:
        return 'Low';
      case SensorStatus.high:
        return 'High';
    }
  }
}

/// حساس واحد مركّب على شجرة معيّنة (treeId إجباري).
/// ده نفس شكل الـ ESP32 node: كل شجرة ليها 4 حساسات.
class SensorModel {
  final String id;
  final String treeId;
  final SensorType type;
  final double value;
  final SensorStatus status;
  final List<double> history;
  final DateTime updatedAt;

  const SensorModel({
    required this.id,
    required this.treeId,
    required this.type,
    required this.value,
    required this.status,
    required this.history,
    required this.updatedAt,
  });

  String get label => type.label;
  String get unit => type.unit;

  SensorModel copyWith({
    double? value,
    SensorStatus? status,
    List<double>? history,
    DateTime? updatedAt,
  }) => SensorModel(
    id: id,
    treeId: treeId,
    type: type,
    value: value ?? this.value,
    status: status ?? this.status,
    history: history ?? this.history,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

/// ملخّص حساس على مستوى الحديقة (متوسط كل الأشجار الأونلاين).
/// بيتحسب من الحساسات الحقيقية، مش بيتخزّن.
class GardenSensorSummary {
  final SensorType type;
  final double average;
  final SensorStatus status;
  final List<double> history;
  final List<SensorModel> sensors;

  const GardenSensorSummary({
    required this.type,
    required this.average,
    required this.status,
    required this.history,
    required this.sensors,
  });

  String get label => type.label;
  String get unit => type.unit;
}
