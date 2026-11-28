import 'package:latlong2/latlong.dart';

class GeoPoint {
  const GeoPoint({
    required this.latitude,
    required this.longitude,
    this.accuracyM,
  });

  factory GeoPoint.fromJson(Map<String, dynamic> json) => GeoPoint(
    latitude: (json['latitude'] as num).toDouble(),
    longitude: (json['longitude'] as num).toDouble(),
    accuracyM: (json['accuracy_m'] as num?)?.toDouble(),
  );

  final double latitude;
  final double longitude;
  final double? accuracyM;

  Map<String, dynamic> toJson() => {
    'latitude': latitude,
    'longitude': longitude,
    'accuracy_m': accuracyM,
  };
}

List<LatLng> decodeLineString(Map<String, dynamic> geometry) {
  if (geometry['type'] != 'LineString') {
    throw const FormatException('Expected GeoJSON LineString');
  }
  return (geometry['coordinates'] as List<dynamic>)
      .map((item) {
        final coordinates = item as List<dynamic>;
        return LatLng(
          (coordinates[1] as num).toDouble(),
          (coordinates[0] as num).toDouble(),
        );
      })
      .toList(growable: false);
}
