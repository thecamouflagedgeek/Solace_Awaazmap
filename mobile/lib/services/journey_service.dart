import '../models/journey_model.dart';
import '../utils/coordinate_utils.dart';
import 'api_service.dart';

class JourneyService {
  const JourneyService(this.api);
  final ApiService api;

  Future<Journey?> active() async {
    final response = await api.request<Map<String, dynamic>>(
      'GET',
      '/journeys/active',
    );
    final journey = response['journey'];
    return journey is Map<String, dynamic> ? Journey.fromJson(journey) : null;
  }

  Future<List<JourneyHistoryItem>> history() async {
    final response = await api.request<Map<String, dynamic>>(
      'GET',
      '/journeys/history',
    );
    return (response['journeys'] as List<dynamic>? ?? [])
        .map(
          (item) => JourneyHistoryItem.fromJson(item as Map<String, dynamic>),
        )
        .toList();
  }

  Future<Journey> start({
    required GeoPoint destination,
    required List<int> contactIds,
    required String destinationName,
    String originName = '',
    List<GeoPoint> routeGeometry = const [],
    double? remainingM,
    int? etaMinutes,
    bool medicalOnSos = false,
  }) => _post('/journeys/start', {
    'destination': destination.toJson(),
    'contact_ids': contactIds,
    'destination_name': destinationName,
    'origin_name': originName,
    'route_geometry': routeGeometry.map((point) => point.toJson()).toList(),
    'remaining_m': remainingM,
    'eta_minutes': etaMinutes,
    'medical_on_sos': medicalOnSos,
    'sharing_consent': true,
  });

  Future<Journey> updateLocation(
    int id,
    GeoPoint location,
    Map<String, dynamic> progress,
  ) => _post('/journeys/$id/location', {...location.toJson(), ...progress});
  Future<Journey> checkIn(int id) => _post('/journeys/$id/check-in', null);
  Future<Map<String, dynamic>> recordCheckIn() =>
      api.request<Map<String, dynamic>>('POST', '/journeys/check-in');
  Future<Journey> alert(int id, String kind) =>
      _post('/journeys/$id/alert', {'kind': kind});

  Future<Journey> updateContacts(int id, List<int> contactIds) async =>
      Journey.fromJson(
        await api.request<Map<String, dynamic>>(
          'PUT',
          '/journeys/$id/contacts',
          data: {'contact_ids': contactIds},
        ),
      );

  Future<Journey> refreshLink(int id) async => Journey.fromJson(
    await api.request<Map<String, dynamic>>('POST', '/journeys/$id/link'),
  );

  Future<Journey> end(int id) => _post('/journeys/$id/end', null);

  Future<Journey> _post(String path, Map<String, dynamic>? data) async =>
      Journey.fromJson(
        await api.request<Map<String, dynamic>>('POST', path, data: data),
      );
}
