import '../utils/coordinate_utils.dart';
import 'route_model.dart';

class Facility {
  const Facility({
    required this.id,
    required this.name,
    this.category,
    required this.location,
    required this.accessibilityStatus,
  });

  factory Facility.fromJson(Map<String, dynamic> json) => Facility(
    id: json['id'] as String,
    name: json['name'] as String,
    category: json['category'] as String?,
    location: GeoPoint.fromJson(json['location'] as Map<String, dynamic>),
    accessibilityStatus: AccessibilityStatus.parse(
      json['accessibility_status'],
    ),
  );

  final String id;
  final String name;
  final String? category;
  final GeoPoint location;
  final AccessibilityStatus accessibilityStatus;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'category': category,
    'location': location.toJson(),
    'accessibility_status': accessibilityStatus.wireValue,
  };
}
