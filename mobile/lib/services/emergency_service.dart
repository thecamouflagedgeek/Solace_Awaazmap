import '../models/emergency_model.dart';
import '../models/rescue_packet.dart';
import '../utils/coordinate_utils.dart';
import 'location_service.dart';
import 'api_service.dart';

class EmergencyService {
  const EmergencyService(this.api, {this.location = const LocationService()});
  final ApiService api;
  final LocationService location;
  static const testMode = true;

  Future<EmergencyIncident> triggerSOS() => createEmergencyIncident(1);

  Future<EmergencyIncident> createEmergencyIncident(int fictionalUserId) async {
    final result = EmergencyIncident.fromJson(
      await api.request<Map<String, dynamic>>(
        'POST',
        '/emergency/sos',
        data: {'user_id': fictionalUserId},
      ),
    );
    if (!result.testMode ||
        result.notificationStatus != NotificationStatus.simulated) {
      throw const ApiException(null);
    }
    return result;
  }

  Future<EmergencyIncident> getNotificationStatus(int id) async =>
      EmergencyIncident.fromJson(
        await api.request<Map<String, dynamic>>('GET', '/emergency/$id'),
      );

  Future<GeoPoint?> getEmergencyLocation() async {
    final position = await location.current();
    return position == null
        ? null
        : GeoPoint(
            latitude: position.latitude,
            longitude: position.longitude,
            accuracyM: position.accuracy,
          );
  }

  Future<RescuePacket> generateRescuePacket(int incidentId) async =>
      RescuePacket.fromJson(
        await api.request<Map<String, dynamic>>(
          'GET',
          '/emergency/$incidentId/rescue-packet',
        ),
      );

  Future<Never> notifyEmergencyContacts() async => throw UnsupportedError(
    'Contact notifications are disabled in this build',
  );

  Future<Never> openEmergencyDialer() async =>
      throw UnsupportedError('Dialling is disabled in this build');
}
