import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../config/app_theme.dart';
import '../models/route_model.dart';
import 'awaaz_basemap.dart';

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
    this.navigation = false,
    this.heading,
    this.accuracy,
    this.extraMarkers = const [],
    this.sections = const [],
    this.onCenterChanged,
    this.initialFitPadding = const EdgeInsets.all(45),
  });

  final MapController? controller;
  final LatLng? start, end, position;
  final List<LatLng> route, alternate;
  final ValueChanged<LatLng>? onTap;
  final VoidCallback? onReady, onUserMove;
  final bool navigation;
  final double? heading, accuracy;
  final List<Marker> extraMarkers;
  final List<RouteSection> sections;
  final ValueChanged<LatLng>? onCenterChanged;
  final EdgeInsets initialFitPadding;

  static Color? sectionColor(String status) => switch (status) {
    'verified' => const Color(0xff176849),
    'barrier' => const Color(0xffb02a34),
    'unknown' => const Color(0xff57515e),
    _ => null,
  };

  @override
  Widget build(BuildContext context) => FlutterMap(
    mapController: controller,
    options: MapOptions(
      initialCenter: start ?? end ?? bandraPilot,
      initialZoom: 16.7,
      backgroundColor: const Color(0xffededeb),
      onMapReady: onReady,
      onPositionChanged: (camera, gesture) {
        if (gesture) onUserMove?.call();
        onCenterChanged?.call(camera.center);
      },
      initialCameraFit: route.length < 2
          ? null
          : CameraFit.bounds(
              bounds: LatLngBounds.fromPoints([...route, ...alternate]),
              padding: initialFitPadding,
              maxZoom: 18,
            ),
      interactionOptions: InteractionOptions(
        flags: navigation
            ? InteractiveFlag.all
            : InteractiveFlag.all & ~InteractiveFlag.rotate,
      ),
      onTap: (_, point) => onTap?.call(point),
    ),
    children: [
      const AwaazBasemap(),
      if (position != null && accuracy != null && accuracy! > 0)
        CircleLayer(
          circles: [
            CircleMarker(
              point: position!,
              radius: accuracy!,
              useRadiusInMeter: true,
              color: const Color(0x282571ce),
              borderColor: const Color(0x752571ce),
              borderStrokeWidth: 1,
            ),
          ],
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
              color: const Color(0xffffb500),
              strokeWidth: 7,
              borderColor: const Color(0xff695229),
              borderStrokeWidth: 1.5,
            ),
          for (final section in sections)
            if (section.geometry.length > 1 &&
                sectionColor(section.status) != null)
              Polyline(
                points: section.geometry,
                color: sectionColor(section.status)!,
                strokeWidth: section.status == 'unknown' ? 1.8 : 2.8,
                pattern: section.status == 'verified'
                    ? const StrokePattern.solid()
                    : const StrokePattern.dotted(),
              ),
        ],
      ),
      MarkerLayer(
        markers: [
          ...extraMarkers,
          if (start != null)
            Marker(
              point: start!,
              width: 30,
              height: 30,
              child: Center(
                child: Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: ink, width: 3),
                  ),
                ),
              ),
            ),
          if (end != null)
            Marker(
              point: end!,
              width: 42,
              height: 42,
              child: const Icon(
                Icons.location_on,
                color: Color(0xff245c72),
                size: 35,
              ),
            ),
          if (position != null)
            Marker(
              point: position!,
              width: 32,
              height: 32,
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  color: Color(0xffffb500),
                  shape: BoxShape.circle,
                  border: Border.fromBorderSide(
                    BorderSide(color: Colors.white, width: 2),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Color(0x77ffb500),
                      blurRadius: 12,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: heading == null
                    ? const Icon(Icons.circle, size: 10, color: Colors.white)
                    : Transform.rotate(
                        angle: heading! * 0.017453292519943295,
                        child: const Icon(
                          Icons.navigation,
                          size: 17,
                          color: Colors.white,
                        ),
                      ),
              ),
            ),
        ],
      ),
      if (!navigation)
        const Align(
          alignment: Alignment.bottomRight,
          child: AwaazMapAttribution(),
        ),
    ],
  );
}
