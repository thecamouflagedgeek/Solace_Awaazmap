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
    this.userId,
    required this.source,
    required this.destination,
    required this.language,
    required this.requirements,
  });

  factory NavigationRequest.fromJson(Map<String, dynamic> json) =>
      NavigationRequest(
        userId: json['user_id'] as int?,
        source: GeoPoint.fromJson(json['source'] as Map<String, dynamic>),
        destination: GeoPoint.fromJson(
          json['destination'] as Map<String, dynamic>,
        ),
        language: json['language'] as String,
        requirements: FunctionalRequirements.fromJson(
          json['requirements'] as Map<String, dynamic>,
        ),
      );

  final int? userId;
  final GeoPoint source;
  final GeoPoint destination;
  final String language;
  final FunctionalRequirements requirements;

  Map<String, dynamic> toJson() => {
    if (userId != null) 'user_id': userId,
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
    this.action,
    this.maneuver,
    this.endsAtDestination = false,
  });

  factory RouteInstruction.fromJson(Map<String, dynamic> json) =>
      RouteInstruction(
        instruction: json['instruction'] as String,
        distanceM: json['distance_m'] as num,
        landmark: json['landmark'] as String?,
        action: json['action'] as String?,
        maneuver: json['maneuver'] as String?,
        endsAtDestination: json['leg_ends_at_destination'] == true,
      );

  final String instruction;
  final num distanceM;
  final String? landmark, action, maneuver;
  final bool endsAtDestination;

  Map<String, dynamic> toJson() => {
    'instruction': instruction,
    'distance_m': distanceM,
    'landmark': landmark,
    if (action != null) 'action': action,
    if (maneuver != null) 'maneuver': maneuver,
    if (endsAtDestination) 'leg_ends_at_destination': true,
  };
}

class RouteSection {
  const RouteSection(this.status, this.geometry, this.feature);
  factory RouteSection.fromJson(Map<String, dynamic> json) => RouteSection(
    json['status'] as String,
    decodeLineString(json['geometry'] as Map<String, dynamic>),
    json['feature'] as String?,
  );

  final String status;
  final List<LatLng> geometry;
  final String? feature;

  Map<String, dynamic> toJson() => {
    'status': status,
    'feature': feature,
    'geometry': _lineString(geometry),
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
    this.shortest = const [],
    this.sections = const [],
    this.verifiedSegments,
    this.shortestDistanceM,
    this.shortestHasStairs,
    this.accessibilityDetail,
    this.maxSlopePercent,
    this.slopeEstimated = false,
    this.steepM,
    this.roughM,
    this.shortestMaxSlopePercent,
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
    verifiedSegments: json['verified_segments'] as int?,
    sections: (json['accessibility_sections'] as List<dynamic>? ?? const [])
        .map((item) => RouteSection.fromJson(item as Map<String, dynamic>))
        .toList(),
    geometry: decodeLineString(json['geometry'] as Map<String, dynamic>),
    shortest: switch (json['comparison']) {
      {'shortest': {'geometry': final Map<String, dynamic> line}} =>
        decodeLineString(line),
      _ => const [],
    },
    shortestDistanceM: switch (json['comparison']) {
      {'shortest': {'distance_m': final num distance}} => distance,
      _ => null,
    },
    shortestHasStairs: switch (json['comparison']) {
      {'shortest': {'stairs_present': final bool stairs}} => stairs,
      _ => null,
    },
    accessibilityDetail: json['accessibility_detail'] as String?,
    maxSlopePercent: json['max_slope_percent'] as num?,
    slopeEstimated: json['max_slope_source'] == 'dem',
    steepM: (json['steep_m'] as num?)?.round(),
    roughM: (json['rough_surface_m'] as num?)?.round(),
    shortestMaxSlopePercent: switch (json['comparison']) {
      {'shortest': {'max_slope_percent': final num slope}} => slope,
      _ => null,
    },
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
  final int? unknownSegments, verifiedSegments;
  final List<RouteSection> sections;
  final List<LatLng> geometry;
  final List<LatLng> shortest;
  final num? shortestDistanceM;
  final bool? shortestHasStairs;
  final String? accessibilityDetail;
  final num? maxSlopePercent, shortestMaxSlopePercent;
  final bool slopeEstimated;
  final int? steepM, roughM;
  final List<RouteInstruction> instructions;

  Map<String, dynamic> toJson() => {
    'route_id': routeId,
    'distance_m': distanceM,
    'estimated_duration_min': estimatedDurationMin,
    'accessibility_status': accessibilityStatus.wireValue,
    'stairs_present': stairsPresent,
    'ramps_available': rampsAvailable,
    'unknown_segments': unknownSegments,
    if (verifiedSegments != null) 'verified_segments': verifiedSegments,
    if (sections.isNotEmpty)
      'accessibility_sections': sections.map((item) => item.toJson()).toList(),
    if (accessibilityDetail != null)
      'accessibility_detail': accessibilityDetail,
    if (shortest.isNotEmpty)
      'comparison': {
        'shortest': {
          'distance_m': shortestDistanceM,
          'stairs_present': shortestHasStairs,
          'geometry': _lineString(shortest),
        },
      },
    'geometry': _lineString(geometry),
    'instructions': instructions.map((item) => item.toJson()).toList(),
  };
}

Map<String, dynamic> _lineString(List<LatLng> points) => {
  'type': 'LineString',
  'coordinates': points
      .map((point) => [point.longitude, point.latitude])
      .toList(),
};

class NavigationPlace {
  const NavigationPlace(this.name, this.point, {this.distanceM});
  factory NavigationPlace.fromJson(Map<String, dynamic> json) =>
      NavigationPlace(
        json['name'] as String,
        LatLng(
          (json['latitude'] as num).toDouble(),
          (json['longitude'] as num).toDouble(),
        ),
        distanceM: json['distance_m'] as num?,
      );

  final String name;
  final LatLng point;
  final num? distanceM;
  Map<String, dynamic> toJson() => {
    'name': name,
    'latitude': point.latitude,
    'longitude': point.longitude,
  };
}

class PlannedRoute {
  const PlannedRoute(
    this.route,
    this.destination,
    this.request, {
    this.voiceInitiated = false,
  });
  final RouteModel route;
  final NavigationPlace destination;
  final NavigationRequest request;
  final bool voiceInitiated;
}
