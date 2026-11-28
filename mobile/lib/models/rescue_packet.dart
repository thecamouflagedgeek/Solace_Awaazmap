import '../utils/coordinate_utils.dart';

class RescuePacket {
  const RescuePacket({
    required this.incidentId,
    this.location,
    this.nearestLandmark,
    this.barriers,
    this.accessibleEntrances,
    this.medicalSummary,
  });

  factory RescuePacket.fromJson(Map<String, dynamic> json) => RescuePacket(
    incidentId: json['incident_id'] as int,
    location: json['location'] == null
        ? null
        : GeoPoint.fromJson(json['location'] as Map<String, dynamic>),
    nearestLandmark: json['nearest_landmark'] as String?,
    barriers: (json['barriers'] as List<dynamic>?)?.cast<String>(),
    accessibleEntrances: (json['accessible_entrances'] as List<dynamic>?)
        ?.cast<String>(),
    medicalSummary: json['medical_summary'] as String?,
  );

  final int incidentId;
  final GeoPoint? location;
  final String? nearestLandmark;
  final List<String>? barriers;
  final List<String>? accessibleEntrances;
  final String? medicalSummary;

  Map<String, dynamic> toJson() => {
    'incident_id': incidentId,
    'location': location?.toJson(),
    'nearest_landmark': nearestLandmark,
    'barriers': barriers,
    'accessible_entrances': accessibleEntrances,
    'medical_summary': medicalSummary,
  };
}
