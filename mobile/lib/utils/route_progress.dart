import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../models/route_model.dart';

class RouteProgress {
  const RouteProgress(
    this.remainingM,
    this.step,
    this.offRoute,
    this.arrived, {
    this.stepRemainingM,
  });

  static RouteProgress measure(
    RouteModel route,
    LatLng point,
    double accuracy,
  ) {
    const distance = Distance(roundResult: false);
    final points = route.geometry;
    if (points.isEmpty || !accuracy.isFinite || accuracy < 0 || accuracy > 60) {
      return RouteProgress(route.distanceM.toDouble(), 0, false, false);
    }
    double total = 0, travelled = 0, closest = double.infinity;
    final scale = math.cos(point.latitude * math.pi / 180);
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1], b = points[i];
      final dx = (b.longitude - a.longitude) * scale;
      final dy = b.latitude - a.latitude;
      final lengthSquared = dx * dx + dy * dy;
      if (lengthSquared == 0) continue;
      final t =
          (((point.longitude - a.longitude) * scale * dx +
                      (point.latitude - a.latitude) * dy) /
                  lengthSquared)
              .clamp(0.0, 1.0);
      final projected = LatLng(
        a.latitude + (b.latitude - a.latitude) * t,
        a.longitude + (b.longitude - a.longitude) * t,
      );
      final gap = distance(point, projected);
      final segment = distance(a, b);
      if (gap < closest) {
        closest = gap;
        travelled = total + segment * t;
      }
      total += segment;
    }
    final remaining = total == 0
        ? distance(point, points.last)
        : route.distanceM * (1 - travelled / total);
    final offRoute = total > 0 && closest > math.max(30, accuracy + 12);
    final arrived =
        !offRoute &&
        remaining <= 18 &&
        accuracy <= 25 &&
        distance(point, points.last) <= 18;
    final steps = route.instructions;
    final legTotal = steps.fold<num>(0, (sum, leg) => sum + leg.distanceM);
    final covered = total == 0 ? 0 : legTotal * travelled / total;
    num boundary = 0;
    var step = 0;
    while (step < steps.length - 1 &&
        covered >= boundary + steps[step].distanceM) {
      boundary += steps[step].distanceM;
      step++;
    }
    return RouteProgress(
      arrived ? 0 : remaining.toDouble(),
      step,
      offRoute,
      arrived,
      stepRemainingM: steps.isEmpty || offRoute || arrived
          ? null
          : math.max(0, boundary + steps[step].distanceM - covered).toDouble(),
    );
  }

  final double remainingM;
  final double? stepRemainingM;
  final int step;
  final bool offRoute, arrived;
}
