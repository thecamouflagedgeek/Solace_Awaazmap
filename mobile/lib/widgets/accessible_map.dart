import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

class AccessibleMap extends StatelessWidget {
  const AccessibleMap({
    super.key,
    required this.center,
    required this.route,
    required this.description,
  });
  final LatLng center;
  final List<LatLng> route;
  final String description;

  @override
  Widget build(BuildContext context) => Semantics(
    label: description,
    image: true,
    child: ExcludeSemantics(
      child: FlutterMap(
        options: MapOptions(
          initialCenter: center,
          initialZoom: 15,
          interactionOptions: const InteractionOptions(
            flags: InteractiveFlag.none,
          ),
        ),
        children: [
          if (route.length >= 2)
            PolylineLayer(
              polylines: [
                Polyline(
                  points: route,
                  strokeWidth: 4,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ],
            ),
        ],
      ),
    ),
  );
}
