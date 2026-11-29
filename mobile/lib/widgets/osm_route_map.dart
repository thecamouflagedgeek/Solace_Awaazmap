import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_theme.dart';

const bandraPilot = LatLng(19.0544, 72.8406);

class OsmRouteMap extends StatelessWidget {
  const OsmRouteMap({
    super.key,
    this.controller,
    this.start,
    this.end,
    this.position,
    this.route = const [],
    this.alternate = const [],
    this.onTap,
    this.onReady,
    this.onUserMove,
  });

  final MapController? controller;
  final LatLng? start, end, position;
  final List<LatLng> route, alternate;
  final ValueChanged<LatLng>? onTap;
  final VoidCallback? onReady, onUserMove;

  @override
  Widget build(BuildContext context) => FlutterMap(
    mapController: controller,
    options: MapOptions(
      initialCenter: start ?? end ?? bandraPilot,
      initialZoom: 16.7,
      backgroundColor: const Color(0xffede8dc),
      onMapReady: onReady,
      onPositionChanged: (_, gesture) {
        if (gesture) onUserMove?.call();
      },
      initialCameraFit: route.length < 2
          ? null
          : CameraFit.bounds(
              bounds: LatLngBounds.fromPoints([...route, ...alternate]),
              padding: const EdgeInsets.all(45),
              maxZoom: 18,
            ),
      interactionOptions: const InteractionOptions(
        flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
      ),
      onTap: (_, point) => onTap?.call(point),
    ),
    children: [
      TileLayer(
        urlTemplate: const String.fromEnvironment(
          'OSM_TILE_URL',
          defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        ),
        userAgentPackageName: 'com.awaazmap.awaazmap',
        maxNativeZoom: 19,
        panBuffer: 0,
      ),
      PolylineLayer(
        polylines: [
          if (alternate.isNotEmpty)
            Polyline(
              points: alternate,
              color: const Color(0xff625a72),
              strokeWidth: 5,
              pattern: const StrokePattern.dotted(),
            ),
          if (route.isNotEmpty)
            Polyline(
              points: route,
              color: gold,
              strokeWidth: 8,
              borderColor: ink,
              borderStrokeWidth: 2,
            ),
        ],
      ),
      MarkerLayer(
        markers: [
          if (start != null)
            Marker(
              point: start!,
              width: 30,
              height: 30,
              child: const Icon(Icons.trip_origin, color: ink, size: 25),
            ),
          if (end != null)
            Marker(
              point: end!,
              width: 42,
              height: 42,
              child: const Icon(Icons.location_on, color: ink, size: 40),
            ),
          if (position != null)
            Marker(
              point: position!,
              width: 32,
              height: 32,
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  color: Color(0xff1766c6),
                  shape: BoxShape.circle,
                  border: Border.fromBorderSide(
                    BorderSide(color: Colors.white, width: 3),
                  ),
                ),
                child: Icon(Icons.navigation, size: 17, color: Colors.white),
              ),
            ),
        ],
      ),
      Align(
        alignment: Alignment.bottomRight,
        child: Material(
          color: paper,
          child: InkWell(
            onTap: () =>
                launchUrl(Uri.https('www.openstreetmap.org', '/copyright')),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Text(
                '© OpenStreetMap contributors',
                style: TextStyle(fontSize: 11),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}
