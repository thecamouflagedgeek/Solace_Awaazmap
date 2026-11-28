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
  final String? shareToken;
  final DateTime? shareExpiresAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'user_id': userId,
    'destination': destination.toJson(),
    'current_location': currentLocation?.toJson(),
    'status': status.name,
    'sharing_consent': sharingConsent,
    'updated_at': updatedAt.toIso8601String(),
    'share_token': shareToken,
    'share_expires_at': shareExpiresAt?.toIso8601String(),
  };
}
