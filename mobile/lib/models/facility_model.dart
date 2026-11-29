import '../utils/coordinate_utils.dart';
import 'route_model.dart';

class Facility {
  const Facility({
    required this.id,
    required this.name,
    this.category,
    required this.location,
    required this.accessibilityStatus,
    this.distanceM,
    this.accessibilityDetail,
    this.osmUrl,
    this.features = const [],
  });

  factory Facility.fromJson(Map<String, dynamic> json) => Facility(
    id: json['id'] as String,
    name: json['name'] as String,
    category: json['category'] as String?,
    distanceM: json['distance_m'] as num?,
    accessibilityDetail: json['accessibility_detail'] as String?,
    osmUrl: json['osm_url'] as String?,
    features: (json['features'] as List<dynamic>? ?? const [])
        .whereType<String>()
        .toList(),
    location: GeoPoint.fromJson(json['location'] as Map<String, dynamic>),
    accessibilityStatus: AccessibilityStatus.parse(
      json['accessibility_status'],
    ),
  );

  final String id;
  final String name;
  final String? category, accessibilityDetail, osmUrl;
  final num? distanceM;
  final List<String> features;
  final GeoPoint location;
  final AccessibilityStatus accessibilityStatus;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'category': category,
    'location': location.toJson(),
    if (distanceM != null) 'distance_m': distanceM,
    if (accessibilityDetail != null)
      'accessibility_detail': accessibilityDetail,
    if (osmUrl != null) 'osm_url': osmUrl,
    if (features.isNotEmpty) 'features': features,
    'accessibility_status': accessibilityStatus.wireValue,
  };
}
