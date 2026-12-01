enum AlertSeverity { critical, attention, info }

/// تنبيه واحد مرتبط بشجرة. [createdAt] بيتحوّل لـ "2 hours ago" في الـ UI.
class AlertModel {
  final String id;
  final String treeId;
  final String treeName;
  final String title;
  final String message;
  final AlertSeverity severity;
  final DateTime createdAt;
  final bool isRead;

  const AlertModel({
    required this.id,
    required this.treeId,
    required this.treeName,
    required this.title,
    required this.message,
    required this.severity,
    required this.createdAt,
    required this.isRead,
  });

  AlertModel copyWith({bool? isRead}) => AlertModel(
        id: id,
        treeId: treeId,
        treeName: treeName,
        title: title,
        message: message,
        severity: severity,
        createdAt: createdAt,
        isRead: isRead ?? this.isRead,
      );
}
