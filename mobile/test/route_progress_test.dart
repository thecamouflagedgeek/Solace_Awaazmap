import 'package:awaazmap/models/route_model.dart';
import 'package:awaazmap/utils/route_progress.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  const route = RouteModel(
    routeId: 'test',
    distanceM: 220,
    estimatedDurationMin: 4,
    accessibilityStatus: AccessibilityStatus.unknown,
    geometry: [LatLng(19, 72.8), LatLng(19.001, 72.8), LatLng(19.002, 72.8)],
    instructions: [
      RouteInstruction(instruction: 'First leg', distanceM: 110),
      RouteInstruction(instruction: 'Second leg', distanceM: 110),
    ],
  );

  test('tracks legs, remaining distance and arrival using accurate fixes', () {
    final start = RouteProgress.measure(route, const LatLng(19, 72.8), 8);
    expect(start.step, 0);
    expect(start.remainingM, 220);
    final mid = RouteProgress.measure(route, const LatLng(19.0015, 72.8), 12);
    expect(mid.step, 1);
    expect(mid.remainingM, closeTo(55, 2));
    expect(mid.arrived, isFalse);
    expect(
      RouteProgress.measure(route, route.geometry.last, 10).arrived,
      isTrue,
    );
    expect(
      RouteProgress.measure(route, route.geometry.last, 70).arrived,
      isFalse,
    );
  });

  test('detects a missed route and requires proximity to the final point', () {
    final off = RouteProgress.measure(route, const LatLng(19.002, 72.802), 8);
    expect(off.offRoute, isTrue);
    expect(off.arrived, isFalse);
    expect(
      RouteProgress.measure(route, const LatLng(19.0017, 72.8), 8).arrived,
      isFalse,
    );
  });
}
