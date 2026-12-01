import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;

enum IrrigationStatus { pending, running, done, cancelled, failed }

extension IrrigationStatusX on IrrigationStatus {
  String get label {
    switch (this) {
      case IrrigationStatus.pending:
        return 'Waiting for valve';
      case IrrigationStatus.running:
        return 'Running';
      case IrrigationStatus.done:
        return 'Done';
      case IrrigationStatus.cancelled:
        return 'Cancelled';
      case IrrigationStatus.failed:
        return 'Failed';
    }
  }
}

/// أمر ري = سطر في سجل الري.
/// التطبيق بيكتبه بحالة pending، والـ ESP32 بيحوّله running ثم done.
///   users/{uid}/irrigation_events/{id}
class IrrigationEvent {
  final String id;
  final String zoneId;
  final String zoneName;
  final int durationMinutes;
  final IrrigationStatus status;
  final DateTime requestedAt;
  final DateTime? startedAt;
  final DateTime? finishedAt;

  /// لو الـ ESP32 عنده حساس تدفق بيكتب الكمية الفعلية هنا.
  final double? litersUsed;

  /// manual | recommendation
  final String source;

  /// true = الصمام اتحاكى (مش صمام حقيقي).
  final bool simulated;

  const IrrigationEvent({
    required this.id,
    required this.zoneId,
    required this.zoneName,
    required this.durationMinutes,
    required this.status,
    required this.requestedAt,
    this.startedAt,
    this.finishedAt,
    this.litersUsed,
    this.source = 'manual',
    this.simulated = false,
  });

  bool get isActive =>
      status == IrrigationStatus.pending || status == IrrigationStatus.running;

  /// بنحسبه في استهلاك المية لو اتنفّذ أو شغّال.
  bool get countsForWater =>
      status == IrrigationStatus.done || status == IrrigationStatus.running;

  /// الكمية: الفعلية لو متسجلة، وإلا المدة × تدفق الصمام (تقدير).
  double liters(double flowLitersPerMinute) =>
      litersUsed ?? durationMinutes * flowLitersPerMinute;

  bool get litersAreMeasured => litersUsed != null;

  factory IrrigationEvent.fromJson(String id, Map<String, dynamic> j) =>
      IrrigationEvent(
        id: id,
        zoneId: (j['zoneId'] as String?) ?? '',
        zoneName: (j['zoneName'] as String?) ?? 'Zone',
        durationMinutes: (j['durationMinutes'] as num?)?.toInt() ?? 0,
        status: IrrigationStatus.values.asNameMap()[j['status']] ??
            IrrigationStatus.pending,
        requestedAt: _time(j['requestedAt']) ?? DateTime.now(),
        startedAt: _time(j['startedAt']),
        finishedAt: _time(j['finishedAt']),
        litersUsed: (j['litersUsed'] as num?)?.toDouble(),
        source: (j['source'] as String?) ?? 'manual',
        simulated: (j['simulated'] as bool?) ?? false,
      );

  static DateTime? _time(dynamic v) {
    if (v is Timestamp) return v.toDate();
    if (v is String) return DateTime.tryParse(v);
    if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
    return null;
  }
}