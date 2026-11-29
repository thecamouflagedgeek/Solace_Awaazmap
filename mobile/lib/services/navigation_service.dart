import 'package:latlong2/latlong.dart';

import '../l10n/app_localizations.dart';
import '../models/route_model.dart';
import '../models/transit_model.dart';
import 'api_service.dart';

class NavigationService {
  const NavigationService(this.api);
  final ApiService api;
  static const _routingTimeout = Duration(seconds: 25);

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

  /// Public transport journeys (train, metro, bus ...) with accessibility of each station.
  Future<List<TransitJourney>> requestJourneys(
    NavigationRequest request,
  ) async {
    final json = await api.request<Map<String, dynamic>>(
      'POST',
      '/transit/journeys',
      data: request.toJson(),
      receiveTimeout: _routingTimeout,
    );
    return (json['journeys'] as List<dynamic>)
        .map((item) => TransitJourney.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<RouteModel> requestRoute(NavigationRequest request) async =>
      RouteModel.fromJson(
        await api.request<Map<String, dynamic>>(
          'POST',
          '/navigation/route',
          data: request.toJson(),
          receiveTimeout: _routingTimeout,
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
  'receive_timeout' => strings.navRoutingTimeout,
  'too_far' => strings.navTooFar,
  'no_transit_route' => strings.transitNoRoute,
  'transit_not_ready' => strings.transitNotReady,
  _ => error.statusCode == 404 ? strings.navBackendMissing : strings.navFailure,
};
