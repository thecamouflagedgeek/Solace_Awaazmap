import 'package:latlong2/latlong.dart';

import '../models/station_access.dart';
import 'api_service.dart';

class StationService {
  const StationService(this.api);
  final ApiService api;

  Future<List<TransportStopInfo>> nearbyStops(
    LatLng center, {
    String? mode,
  }) async {
    final json = await api.request<Map<String, dynamic>>(
      'GET',
      '/transport/stops',
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(seconds: 20),
      query: {
        'lat': center.latitude,
        'lon': center.longitude,
        'limit': 8,
        'mode': ?mode,
      },
    );
    return (json['results'] as List<dynamic>)
        .map((item) => TransportStopInfo.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<StationAccess> access(String stopId, {LatLng? from}) async =>
      StationAccess.fromJson(
        await api.request<Map<String, dynamic>>(
          'GET',
          '/transport/stops/${Uri.encodeComponent(stopId)}/accessibility',
          connectTimeout: const Duration(seconds: 25),
          receiveTimeout: const Duration(seconds: 25),
          query: {
            if (from != null) 'from_lat': from.latitude,
            if (from != null) 'from_lon': from.longitude,
          },
        ),
      );
}
