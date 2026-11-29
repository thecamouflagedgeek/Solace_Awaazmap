import 'package:latlong2/latlong.dart';

class TransportStopInfo {
  const TransportStopInfo({
    required this.stopId,
    required this.name,
    required this.point,
    required this.status,
    this.mode = 'bus',
    this.distanceM,
  });

  factory TransportStopInfo.fromJson(Map<String, dynamic> json) =>
      TransportStopInfo(
        stopId: json['stop_id'] as String,
        name: json['name'] as String? ?? '',
        point: LatLng(
          (json['latitude'] as num).toDouble(),
          (json['longitude'] as num).toDouble(),
        ),
        status: json['accessibility_status'] as String? ?? 'unknown',
        mode: json['mode'] as String? ?? 'bus',
        distanceM: json['distance_m'] as num?,
      );

  final String stopId, name, status, mode;
  final LatLng point;
  final num? distanceM;
}

class StationFeature {
  const StationFeature({
    required this.type,
    required this.status,
    required this.distanceM,
    required this.direction,
    required this.verified,
    required this.demo,
    this.name,
    this.steep = false,
  });

  factory StationFeature.fromJson(Map<String, dynamic> json) => StationFeature(
    type: json['type'] as String,
    status: json['status'] as String? ?? 'unknown',
    distanceM: (json['distance_m'] as num?)?.round() ?? 0,
    direction: json['direction'] as String? ?? 'n',
    verified: json['verified'] == true,
    demo: json['demo'] == true,
    name: json['name'] as String?,
    steep: json['steep'] == true,
  );

  final String type, status, direction;
  final int distanceM;
  final bool verified, demo, steep;
  final String? name;
}

class StepFreeAlternative {
  const StepFreeAlternative({
    required this.name,
    required this.straightLineM,
    this.routeM,
    this.routeMinutes,
  });

  factory StepFreeAlternative.fromJson(Map<String, dynamic> json) {
    final route = json['step_free_route'] as Map<String, dynamic>?;
    return StepFreeAlternative(
      name: json['name'] as String? ?? '',
      straightLineM: (json['straight_line_m'] as num?)?.round() ?? 0,
      routeM: (route?['distance_m'] as num?)?.round(),
      routeMinutes: (route?['minutes'] as num?)?.round(),
    );
  }

  final String name;
  final int straightLineM;
  final int? routeM, routeMinutes;
}

class AccessRoute {
  const AccessRoute({
    required this.distanceM,
    required this.minutes,
    required this.shortestM,
    required this.shortestHasStairs,
    required this.steps,
  });

  factory AccessRoute.fromJson(Map<String, dynamic> json) => AccessRoute(
    distanceM: (json['distance_m'] as num).round(),
    minutes: (json['estimated_duration_min'] as num).round(),
    shortestM: (json['shortest_distance_m'] as num?)?.round(),
    shortestHasStairs: json['shortest_has_stairs'] == true,
    steps: ((json['instructions'] as List<dynamic>?) ?? const [])
        .map((item) => (item as Map<String, dynamic>)['instruction'] as String)
        .toList(),
  );

  final int distanceM, minutes;
  final int? shortestM;
  final bool shortestHasStairs;
  final List<String> steps;
}

class StationAccess {
  const StationAccess({
    required this.stop,
    required this.level,
    required this.features,
    required this.alternatives,
    required this.helpPhone,
    this.route,
    this.routeErrorCode,
  });

  factory StationAccess.fromJson(Map<String, dynamic> json) => StationAccess(
    stop: TransportStopInfo.fromJson(json['stop'] as Map<String, dynamic>),
    level:
        (json['summary'] as Map<String, dynamic>)['step_free'] as String? ??
        'unknown',
    features: ((json['features'] as List<dynamic>?) ?? const [])
        .map((item) => StationFeature.fromJson(item as Map<String, dynamic>))
        .toList(),
    alternatives: ((json['alternatives'] as List<dynamic>?) ?? const [])
        .map(
          (item) => StepFreeAlternative.fromJson(item as Map<String, dynamic>),
        )
        .toList(),
    helpPhone:
        (json['help'] as Map<String, dynamic>?)?['phone'] as String? ?? '139',
    route: json['access_route'] == null
        ? null
        : AccessRoute.fromJson(json['access_route'] as Map<String, dynamic>),
    routeErrorCode:
        (json['access_route_error'] as Map<String, dynamic>?)?['code']
            as String?,
  );

  final TransportStopInfo stop;
  final String level, helpPhone;
  final List<StationFeature> features;
  final List<StepFreeAlternative> alternatives;
  final AccessRoute? route;
  final String? routeErrorCode;

  bool get hasRouteError => route == null && routeErrorCode != null;
}
