import 'package:awaazmap/models/emergency_model.dart';
import 'package:awaazmap/models/route_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'route preserves unknown accessibility and GeoJSON coordinate order',
    () {
      final route = RouteModel.fromJson({
        'route_id': 'R001',
        'distance_m': 480,
        'estimated_duration_min': 12,
        'geometry': {
          'type': 'LineString',
          'coordinates': [
            [72.83, 19.05],
          ],
        },
        'instructions': <Object>[],
      });
      expect(route.accessibilityStatus, AccessibilityStatus.unknown);
      expect(route.stairsPresent, isNull);
      expect(route.geometry.single.latitude, 19.05);
      expect(route.geometry.single.longitude, 72.83);
      expect(RouteModel.fromJson(route.toJson()).geometry, route.geometry);
    },
  );

  test('simulated notification survives serialization', () {
    final incident = EmergencyIncident(
      1,
      1,
      DateTime.utc(2026),
      NotificationStatus.simulated,
      true,
    );
    expect(
      EmergencyIncident.fromJson(incident.toJson()).notificationStatus,
      NotificationStatus.simulated,
    );
  });
}
