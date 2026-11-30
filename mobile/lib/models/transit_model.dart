import 'package:latlong2/latlong.dart';

import '../utils/coordinate_utils.dart';
import 'route_model.dart';

class TransitStation {
  const TransitStation({
    required this.name,
    required this.mode,
    required this.level,
    required this.features,
    required this.point,
    this.stopId,
  });

  factory TransitStation.fromJson(Map<String, dynamic> json) => TransitStation(
    name: json['name'] as String? ?? '',
    mode: json['mode'] as String? ?? 'bus',
    level: json['level'] as String? ?? 'unknown',
    features: ((json['features'] as List<dynamic>?) ?? const []).cast<String>(),
    point: LatLng(
      (json['latitude'] as num).toDouble(),
      (json['longitude'] as num).toDouble(),
    ),
    stopId: json['stop_id'] as String?,
  );

  final String name, mode, level;
  final List<String> features;
  final LatLng point;
  final String? stopId;
}

class TransitLeg {
  const TransitLeg({
    required this.isRide,
    required this.minutes,
    this.role,
    this.mode,
    this.line,
    this.ref,
    this.towards,
    this.from,
    this.to,
    this.stops = 0,
    this.distanceM = 0,
    this.stairs,
    this.error,
    this.estimated = false,
    this.intermediate = const [],
    this.steps = const [],
  });

  factory TransitLeg.fromJson(Map<String, dynamic> json) {
    TransitStation? station(Object? value) => value == null
        ? null
        : TransitStation.fromJson(value as Map<String, dynamic>);
    return TransitLeg(
      isRide: json['type'] == 'ride',
      role: json['role'] as String?,
      mode: json['mode'] as String?,
      line: json['line'] as String?,
      ref: json['ref'] as String?,
      towards: json['towards'] as String?,
      from: station(json['from']),
      to: station(json['to']),
      stops: (json['stops'] as num?)?.round() ?? 0,
      minutes: (json['minutes'] as num?)?.round() ?? 0,
      distanceM: (json['distance_m'] as num?)?.round() ?? 0,
      stairs: json['stairs_present'] as bool?,
      error: json['error'] as String?,
      estimated: json['estimated'] == true,
      intermediate: ((json['intermediate'] as List<dynamic>?) ?? const [])
          .cast<String>(),
      steps: ((json['instructions'] as List<dynamic>?) ?? const [])
          .map(
            (item) => (item as Map<String, dynamic>)['instruction'] as String,
          )
          .toList(),
    );
  }

  final bool isRide, estimated;
  final int minutes, stops, distanceM;
  final String? role, mode, line, ref, towards, error;
  final TransitStation? from, to;
  final bool? stairs;
  final List<String> intermediate, steps;
}

class TransitIssue {
  const TransitIssue({
    required this.code,
    required this.station,
    required this.roles,
    this.stopId,
  });

  factory TransitIssue.fromJson(Map<String, dynamic> json) => TransitIssue(
    code: json['code'] as String? ?? 'unknown',
    station: json['station'] as String? ?? '',
    roles: ((json['roles'] as List<dynamic>?) ?? const []).cast<String>(),
    stopId: json['stop_id'] as String?,
  );

  final String code, station;
  final List<String> roles;
  final String? stopId;
}

class TransitJourney {
  const TransitJourney({
    required this.id,
    required this.minutes,
    required this.changes,
    required this.walkM,
    required this.level,
    required this.issues,
    required this.relaxed,
    required this.legs,
    required this.geometry,
    required this.stepFreeRequested,
  });

  factory TransitJourney.fromJson(Map<String, dynamic> json) {
    final access = json['accessibility'] as Map<String, dynamic>? ?? const {};
    return TransitJourney(
      id: json['id'] as String? ?? 'best',
      minutes: (json['minutes'] as num).round(),
      changes: (json['changes'] as num?)?.round() ?? 0,
      walkM: (json['walk_m'] as num?)?.round() ?? 0,
      level: access['level'] as String? ?? 'unknown',
      stepFreeRequested: access['step_free_requested'] == true,
      issues: ((access['issues'] as List<dynamic>?) ?? const [])
          .map((item) => TransitIssue.fromJson(item as Map<String, dynamic>))
          .toList(),
      relaxed: json['relaxed_access'] == true,
      legs: (json['legs'] as List<dynamic>)
          .map((item) => TransitLeg.fromJson(item as Map<String, dynamic>))
          .toList(),
      geometry: decodeLineString(json['geometry'] as Map<String, dynamic>),
    );
  }

  final String id, level;
  final int minutes, changes, walkM;
  final bool relaxed, stepFreeRequested;
  final List<TransitIssue> issues;
  final List<TransitLeg> legs;
  final List<LatLng> geometry;
}

class TransitPlan {
  const TransitPlan(this.journeys, this.origin, this.destination);
  final List<TransitJourney> journeys;
  final NavigationPlace origin, destination;
}

class TransitDraft {
  const TransitDraft({this.origin, this.destination});
  final NavigationPlace? origin, destination;
}

/// Opens the Transport screen on a given stop (from a journey leg).
class TransportTarget {
  const TransportTarget(this.stopId, this.point, this.mode);
  final String stopId, mode;
  final LatLng point;
}
