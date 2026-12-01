enum IrrigationMode { auto, manual }

extension IrrigationModeX on IrrigationMode {
  String get label => this == IrrigationMode.auto ? 'Automatic' : 'Manual';
}

/// حالة الري العامة للحديقة.
class IrrigationModel {
  final bool isOn;
  final IrrigationMode mode;
  final int durationMinutes;
  final double waterUsagePercent;
  final List<String> scheduleTimes;

  const IrrigationModel({
    required this.isOn,
    required this.mode,
    required this.durationMinutes,
    required this.waterUsagePercent,
    required this.scheduleTimes,
  });

  IrrigationModel copyWith({
    bool? isOn,
    IrrigationMode? mode,
    int? durationMinutes,
    double? waterUsagePercent,
    List<String>? scheduleTimes,
  }) =>
      IrrigationModel(
        isOn: isOn ?? this.isOn,
        mode: mode ?? this.mode,
        durationMinutes: durationMinutes ?? this.durationMinutes,
        waterUsagePercent: waterUsagePercent ?? this.waterUsagePercent,
        scheduleTimes: scheduleTimes ?? this.scheduleTimes,
      );

  Map<String, dynamic> toJson() => {
    'isOn': isOn,
    'mode': mode.name,
    'durationMinutes': durationMinutes,
    'waterUsagePercent': waterUsagePercent,
    'scheduleTimes': scheduleTimes,
  };

  factory IrrigationModel.fromJson(Map<String, dynamic> j) {
    final times =
        (j['scheduleTimes'] as List?)?.cast<String>() ?? const <String>[];
    return IrrigationModel(
      isOn: j['isOn'] as bool? ?? false,
      mode: IrrigationMode.values.asNameMap()[j['mode']] ?? IrrigationMode.auto,
      durationMinutes: (j['durationMinutes'] as num?)?.toInt() ?? 15,
      waterUsagePercent: (j['waterUsagePercent'] as num?)?.toDouble() ?? 0,
      scheduleTimes: times.isEmpty ? const ['6:00 AM'] : times,
    );
  }
}