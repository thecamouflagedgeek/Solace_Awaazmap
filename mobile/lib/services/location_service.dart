import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

import 'permission_service.dart';

class LocationService {
  const LocationService([this.permissions = const PermissionService()]);
  final PermissionService permissions;

  Future<bool> enable() async {
    if (!await Geolocator.isLocationServiceEnabled()) return false;
    if (kIsWeb) {
      // The browser asks for permission when requesting the fix. Some browsers
      // cannot report that permission through the Permissions API in advance.
      return await Geolocator.checkPermission() !=
          LocationPermission.deniedForever;
    }
    return (await permissions.requestLocation()).isGranted;
  }

  Stream<Position> watch() => Geolocator.getPositionStream(
    locationSettings: const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 4,
    ),
  );

  Future<Position?> current() async {
    if (!await enable()) return null;
    return Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        timeLimit: Duration(seconds: 10),
      ),
    );
  }
}
