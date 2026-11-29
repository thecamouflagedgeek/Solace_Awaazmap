import 'package:latlong2/latlong.dart';

import '../l10n/app_localizations.dart';
import '../models/route_model.dart';
import 'api_service.dart';

class NavigationService {
  const NavigationService(this.api);
  final ApiService api;

  Future<List<NavigationPlace>> findPlaces(String query, LatLng origin) async {
    final json = await api.request<Map<String, dynamic>>(
      'GET',
      '/destinations/resolve',
      query: {
        'q': query,
        'lat': origin.latitude,
        'lon': origin.longitude,
        'limit': 6,
      },
    );
    return (json['candidates'] as List<dynamic>)
        .map((item) => NavigationPlace.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<RouteModel> requestRoute(NavigationRequest request) async =>
      RouteModel.fromJson(
        await api.request<Map<String, dynamic>>(
          'POST',
          '/navigation/route',
          data: request.toJson(),
        ),
      );
}

String routeFailure(
  ApiException error,
  AppLocalizations strings,
) => switch (error.code) {
  'origin_outside_coverage' => strings.navOriginOutside,
  'destination_outside_coverage' => strings.navDestinationOutside,
  'accessibility_constraints' || 'unreachable' => strings.navNoRoute,
  'routing_not_ready' => strings.navGraphMissing,
  _ => error.statusCode == 404 ? strings.navBackendMissing : strings.navFailure,
};
