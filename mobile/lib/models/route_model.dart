import 'package:latlong2/latlong.dart';

import '../utils/coordinate_utils.dart';
import 'user_profile.dart';

enum AccessibilityStatus {
  verifiedForProfile('verified_for_profile'),
  inaccessible('inaccessible'),
  unknown('unknown');

  const AccessibilityStatus(this.wireValue);
  final String wireValue;

  static AccessibilityStatus parse(Object? input) =>
      values.where((item) => item.wireValue == input).firstOrNull ?? unknown;
}

class NavigationRequest {
  const NavigationRequest({
    required this.userId,
    required this.source,
    required this.destination,
    required this.language,
    required this.requirements,
  });

  factory NavigationRequest.fromJson(Map<String, dynamic> json) =>
      NavigationRequest(
        userId: json['user_id'] as int,
        source: GeoPoint.fromJson(json['source'] as Map<String, dynamic>),
        destination: GeoPoint.fromJson(
          json['destination'] as Map<String, dynamic>,
        ),
        language: json['language'] as String,
        requirements: FunctionalRequirements.fromJson(
          json['requirements'] as Map<String, dynamic>,
        ),
      );

  final int userId;
  final GeoPoint source;
  final GeoPoint destination;
  final String language;
  final FunctionalRequirements requirements;

  Map<String, dynamic> toJson() => {
    'user_id': userId,
    'source': source.toJson(),
    'destination': destination.toJson(),
    'language': language,
    'requirements': requirements.toJson(),
  };
}

class RouteInstruction {
  const RouteInstruction({
    required this.instruction,
    required this.distanceM,
    this.landmark,
  });

  factory RouteInstruction.fromJson(Map<String, dynamic> json) =>
      RouteInstruction(
        instruction: json['instruction'] as String,
        distanceM: json['distance_m'] as num,
        landmark: json['landmark'] as String?,
      );

  final String instruction;
  final num distanceM;
  final String? landmark;

  Map<String, dynamic> toJson() => {
    'instruction': instruction,
    'distance_m': distanceM,
    'landmark': landmark,
  };
}

class RouteModel {
  const RouteModel({
    required this.routeId,
    required this.distanceM,
    required this.estimatedDurationMin,
    required this.accessibilityStatus,
    this.stairsPresent,
    this.rampsAvailable,
    this.unknownSegments,
    required this.geometry,
    required this.instructions,
  });

  factory RouteModel.fromJson(Map<String, dynamic> json) => RouteModel(
    routeId: json['route_id'] as String,
    distanceM: json['distance_m'] as num,
    estimatedDurationMin: json['estimated_duration_min'] as num,
    accessibilityStatus: AccessibilityStatus.parse(
      json['accessibility_status'],
    ),
    stairsPresent: json['stairs_present'] as bool?,
    rampsAvailable: json['ramps_available'] as int?,
    unknownSegments: json['unknown_segments'] as int?,
    geometry: decodeLineString(json['geometry'] as Map<String, dynamic>),
    instructions: (json['instructions'] as List<dynamic>)
        .map((item) => RouteInstruction.fromJson(item as Map<String, dynamic>))
        .toList(),
  );

  final String routeId;
  final num distanceM;
  final num estimatedDurationMin;
  final AccessibilityStatus accessibilityStatus;
  final bool? stairsPresent;
  final int? rampsAvailable;
  final int? unknownSegments;
  final List<LatLng> geometry;
  final List<RouteInstruction> instructions;

  Map<String, dynamic> toJson() => {
    'route_id': routeId,
    'distance_m': distanceM,
    'estimated_duration_min': estimatedDurationMin,
    'accessibility_status': accessibilityStatus.wireValue,
    'stairs_present': stairsPresent,
    'ramps_available': rampsAvailable,
    'unknown_segments': unknownSegments,
    'geometry': {
      'type': 'LineString',
      'coordinates': geometry
          .map((point) => [point.longitude, point.latitude])
          .toList(),
    },
    'instructions': instructions.map((item) => item.toJson()).toList(),
  };
}
