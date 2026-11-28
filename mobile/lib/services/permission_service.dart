import 'package:permission_handler/permission_handler.dart';

class PermissionService {
  const PermissionService();

  Future<PermissionStatus> microphoneStatus() => Permission.microphone.status;
  Future<PermissionStatus> requestMicrophone() =>
      Permission.microphone.request();
  Future<PermissionStatus> locationStatus() =>
      Permission.locationWhenInUse.status;
  Future<PermissionStatus> requestLocation() =>
      Permission.locationWhenInUse.request();
  Future<bool> openSettings() => openAppSettings();
}
