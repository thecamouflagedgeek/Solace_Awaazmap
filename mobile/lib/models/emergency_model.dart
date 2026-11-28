enum NotificationStatus { pending, sent, delivered, failed, simulated }

class EmergencyIncident {
  const EmergencyIncident(
    this.id,
    this.userId,
    this.createdAt,
    this.notificationStatus,
    this.testMode,
  );

  factory EmergencyIncident.fromJson(Map<String, dynamic> json) =>
      EmergencyIncident(
        json['id'] as int,
        json['user_id'] as int,
        DateTime.parse(json['created_at'] as String),
        NotificationStatus.values.byName(json['notification_status'] as String),
        json['test_mode'] as bool,
      );

  final int id;
  final int userId;
  final DateTime createdAt;
  final NotificationStatus notificationStatus;
  final bool testMode;

  Map<String, dynamic> toJson() => {
    'id': id,
    'user_id': userId,
    'created_at': createdAt.toIso8601String(),
    'notification_status': notificationStatus.name,
    'test_mode': testMode,
  };
}
