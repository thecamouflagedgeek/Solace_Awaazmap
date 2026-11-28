import '../models/journey_model.dart';
import '../utils/coordinate_utils.dart';
import 'api_service.dart';

class JourneyService {
  const JourneyService(this.api);
  final ApiService api;

  Future<Journey> start({
    required int userId,
    required GeoPoint destination,
    required bool sharingConsent,
  }) async {
    if (!sharingConsent) {
      throw ArgumentError('Journey sharing consent is required');
    }
    return _post('/journeys/start', {
      'user_id': userId,
      'destination': destination.toJson(),
      'sharing_consent': true,
    });
  }

  Future<Journey> updateLocation(int id, GeoPoint location) =>
      _post('/journeys/$id/location', location.toJson());
  Future<Journey> end(int id) => _post('/journeys/$id/end', null);

  Future<Journey> _post(String path, Map<String, dynamic>? data) async =>
      Journey.fromJson(
        await api.request<Map<String, dynamic>>('POST', path, data: data),
      );
}
