import '../utils/coordinate_utils.dart';

enum JourneyStatus { active, ended }

class Journey {
  const Journey({
    required this.id,
    required this.userId,
    required this.destination,
    this.currentLocation,
    required this.status,
    required this.sharingConsent,
    required this.updatedAt,
    this.originName = '',
    this.destinationName = '',
    this.remainingM,
    this.etaMinutes,
    this.progress,
    this.alert,
    this.routeGeometry = const [],
    this.contactIds = const [],
    this.shareToken,
    this.shareExpiresAt,
  });

  factory Journey.fromJson(Map<String, dynamic> json) => Journey(
    id: json['id'] as int,
    userId: json['user_id'] as int,
    destination: GeoPoint.fromJson(json['destination'] as Map<String, dynamic>),
    currentLocation: json['current_location'] == null
        ? null
        : GeoPoint.fromJson(json['current_location'] as Map<String, dynamic>),
    status: JourneyStatus.values.byName(json['status'] as String),
    sharingConsent: json['sharing_consent'] as bool,
    updatedAt: DateTime.parse(json['updated_at'] as String),
    originName: json['origin_name'] as String? ?? '',
    destinationName: json['destination_name'] as String? ?? '',
    remainingM: (json['remaining_m'] as num?)?.toDouble(),
    etaMinutes: json['eta_minutes'] as int?,
    progress: json['progress'] as int?,
    alert: json['alert'] as String?,
    routeGeometry: (json['route_geometry'] as List<dynamic>? ?? [])
        .map((point) => GeoPoint.fromJson(point as Map<String, dynamic>))
        .toList(),
    contactIds: (json['contact_ids'] as List<dynamic>? ?? []).cast<int>(),
    shareToken: json['share_token'] as String?,
    shareExpiresAt: DateTime.tryParse(
      json['share_expires_at'] as String? ?? '',
    ),
  );

  final int id;
  final int userId;
  final GeoPoint destination;
  final GeoPoint? currentLocation;
  final JourneyStatus status;
  final bool sharingConsent;
  final DateTime updatedAt;
  final String originName, destinationName;
  final double? remainingM;
  final int? etaMinutes, progress;
  final String? alert;
  final List<GeoPoint> routeGeometry;
  final List<int> contactIds;
  final String? shareToken;
  final DateTime? shareExpiresAt;

  Journey copyWith({String? shareToken}) => Journey(
    id: id,
    userId: userId,
    destination: destination,
    currentLocation: currentLocation,
    status: status,
    sharingConsent: sharingConsent,
    updatedAt: updatedAt,
    originName: originName,
    destinationName: destinationName,
    remainingM: remainingM,
    etaMinutes: etaMinutes,
    progress: progress,
    alert: alert,
    routeGeometry: routeGeometry,
    contactIds: contactIds,
    shareToken: shareToken ?? this.shareToken,
    shareExpiresAt: shareExpiresAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'user_id': userId,
    'destination': destination.toJson(),
    'current_location': currentLocation?.toJson(),
    'status': status.name,
    'sharing_consent': sharingConsent,
    'updated_at': updatedAt.toIso8601String(),
    'origin_name': originName,
    'destination_name': destinationName,
    'remaining_m': remainingM,
    'eta_minutes': etaMinutes,
    'progress': progress,
    'alert': alert,
    'route_geometry': routeGeometry.map((point) => point.toJson()).toList(),
    'contact_ids': contactIds,
    'share_token': shareToken,
    'share_expires_at': shareExpiresAt?.toIso8601String(),
  };
}

class JourneyHistoryItem {
  const JourneyHistoryItem({
    required this.id,
    required this.destinationName,
    required this.status,
    required this.startedAt,
    this.endedAt,
  });

  factory JourneyHistoryItem.fromJson(Map<String, dynamic> json) =>
      JourneyHistoryItem(
        id: json['id'] as int,
        destinationName: json['destination_name'] as String? ?? 'Destination',
        status: json['status'] as String? ?? 'ended',
        startedAt: DateTime.parse(json['started_at'] as String),
        endedAt: DateTime.tryParse(json['ended_at'] as String? ?? ''),
      );

  final int id;
  final String destinationName, status;
  final DateTime startedAt;
  final DateTime? endedAt;
}
