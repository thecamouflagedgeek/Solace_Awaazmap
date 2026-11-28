import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

import 'permission_service.dart';

class LocationService {
  const LocationService([this.permissions = const PermissionService()]);
  final PermissionService permissions;

  Future<Position?> current() async {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    if (!(await permissions.requestLocation()).isGranted) return null;
    return Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        timeLimit: Duration(seconds: 10),
      ),
    );
  }
}
