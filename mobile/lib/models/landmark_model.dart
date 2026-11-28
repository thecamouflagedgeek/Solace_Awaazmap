import '../utils/coordinate_utils.dart';

class Landmark {
  const Landmark({
    required this.id,
    required this.name,
    required this.location,
  });

  factory Landmark.fromJson(Map<String, dynamic> json) => Landmark(
    id: json['id'] as String,
    name: json['name'] as String,
    location: GeoPoint.fromJson(json['location'] as Map<String, dynamic>),
  );

  final String id;
  final String name;
  final GeoPoint location;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'location': location.toJson(),
  };
}
