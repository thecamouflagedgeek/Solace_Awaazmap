import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_theme.dart';
import 'design.dart';
import '../l10n/app_localizations.dart';
import '../models/facility_model.dart';
import '../models/route_model.dart';
import '../providers/app_provider.dart';
import '../screens/voice_choice.dart';
import 'voice_command_panel.dart';
import 'accessibility_badge.dart';
import 'awaaz_basemap.dart';
import 'osm_route_map.dart';
import 'sos_button.dart';

class NavigationMapShell extends StatefulWidget {
  const NavigationMapShell({
    super.key,
    required this.plan,
    required this.controller,
    required this.banner,
    required this.summary,
    required this.details,
    this.primaryAction,
    this.remainingDistanceM,
    this.compare = false,
    this.position,
    this.accuracy,
    this.heading,
    this.onReady,
    this.onUserMove,
    this.onRecenter,
    this.onVoiceCommand,
  });

  final PlannedRoute plan;
  final MapController controller;
  final Widget banner, summary;
  final Widget? primaryAction;
  final num? remainingDistanceM;
  final List<Widget> details;
  final bool compare;
  final LatLng? position;
  final double? accuracy, heading;
  final VoidCallback? onReady, onUserMove, onRecenter;
  final VoiceCommandHandler? onVoiceCommand;

  @override
  State<NavigationMapShell> createState() => _NavigationMapShellState();
}

class _NavigationMapShellState extends State<NavigationMapShell> {
  static const _initialExtent = .29;
  final _extent = ValueNotifier<double>(_initialExtent);
  final _rotation = ValueNotifier<double>(0);
  Timer? _debounce;
  LatLng? _requestedCenter;
  List<Facility> _facilities = const [];
  bool _ready = false;
  bool _facilitiesUnavailable = false;
  int _request = 0;

  AppLocalizations get strings => AppLocalizations.of(context)!;

  @override
  void dispose() {
    _debounce?.cancel();
    _extent.dispose();
    _rotation.dispose();
    super.dispose();
  }

  void _center(LatLng point) {
    if (_ready) _trackRotation();
    if (_requestedCenter case final previous?) {
      if (const Distance()(previous, point) < 350) {
        _debounce?.cancel();
        return;
      }
    }
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 400),
      () => _loadMarkers(point),
    );
  }

  void _trackRotation() {
    _rotation.value = widget.controller.camera.rotation;
  }

  Future<void> _loadMarkers(LatLng center) async {
    if (!mounted) return;
    _requestedCenter = center;
    final request = ++_request;
    try {
      final response = await context
          .read<AppProvider>()
          .api
          .request<Map<String, dynamic>>(
            'GET',
            '/facilities/live-nearby',
            query: {
              'lat': center.latitude,
              'lon': center.longitude,
              'radius_m': 750,
              'per_category': 3,
              'limit': 24,
            },
            receiveTimeout: const Duration(seconds: 18),
          );
      final results = (response['results'] as List<dynamic>)
          .map((item) => Facility.fromJson(item as Map<String, dynamic>))
          .toList();
      if (mounted && request == _request) {
        setState(() {
          _facilities = results;
          _facilitiesUnavailable = false;
        });
      }
    } catch (_) {
      if (mounted && request == _request) {
        setState(() {
          _facilities = const [];
          _facilitiesUnavailable = true;
        });
      }
    }
  }

  void _fit(BuildContext context) {
    if (!_ready) return;
    final points = [
      ...widget.plan.route.geometry,
      if (widget.compare) ...widget.plan.route.shortest,
    ];
    if (points.length < 2) return;
    widget.controller.rotate(0);
    widget.controller.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(points),
        padding: _padding(MediaQuery.sizeOf(context).height, _extent.value),
        maxZoom: 18,
      ),
    );
    _trackRotation();
  }

  EdgeInsets _padding(double height, double extent) => EdgeInsets.fromLTRB(
    32,
    math.min(130, height * .24),
    64,
    math.min(height * (.23 + .17 * extent), 240),
  );

  IconData _icon(String? category) => switch (category) {
    'hospital' => Icons.local_hospital,
    'pharmacy' => Icons.local_pharmacy,
    'entrance' => Icons.door_front_door_outlined,
    'lift' => Icons.elevator_outlined,
    'ramp' => Icons.accessible_forward,
    'stairs' => Icons.stairs_outlined,
    'toilets' => Icons.wc,
    'station' => Icons.train_outlined,
    'resting_point' => Icons.weekend_outlined,
    _ => Icons.place_outlined,
  };

  String _label(String? category) => switch (category) {
    'hospital' => strings.categoryHospitals,
    'pharmacy' => strings.categoryPharmacies,
    'entrance' => strings.categoryEntrances,
    'lift' => strings.facilityLift,
    'ramp' => strings.facilityRamp,
    'stairs' => strings.navStairs,
    'toilets' => strings.categoryWashrooms,
    'station' => strings.categoryStations,
    'resting_point' => strings.categoryRest,
    _ => strings.nearbyFacilities,
  };

  void _showInfo(
    String title,
    String? category, {
    Facility? facility,
    RouteSection? section,
  }) {
    final uri = Uri.tryParse(facility?.osmUrl ?? '');
    final strings = this.strings;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(_icon(category), color: ink),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (facility != null) ...[
                Text(switch (facility.accessibilityDetail) {
                  'yes' || 'designated' => strings.facilityAccessible,
                  'limited' => strings.facilityPartial,
                  'no' => strings.requirementsUnmet,
                  _ => strings.accessUnknown,
                }),
                Text(strings.facilityMappedDetail),
                if (uri != null &&
                    uri.scheme == 'https' &&
                    uri.host == 'www.openstreetmap.org')
                  TextButton.icon(
                    onPressed: () =>
                        launchUrl(uri, mode: LaunchMode.externalApplication),
                    icon: const Icon(Icons.open_in_new),
                    label: Text(strings.facilityOpenMap),
                  ),
              ],
              if (section != null)
                Text(switch (section.status) {
                  'verified' => strings.navVerifiedSection,
                  'barrier' => strings.navKnownBarrier,
                  'unknown' => strings.navUnverifiedSection,
                  _ => strings.navMappedSection,
                }),
            ],
          ),
        ),
      ),
    );
  }

  List<Marker> _markers() => [
    for (final entry in _facilities)
      _marker(
        LatLng(entry.location.latitude, entry.location.longitude),
        entry.category,
        entry.name.isEmpty ? _label(entry.category) : entry.name,
        () => _showInfo(
          entry.name.isEmpty ? _label(entry.category) : entry.name,
          entry.category,
          facility: entry,
        ),
      ),
    for (final section
        in widget.plan.route.sections
            .where(
              (section) =>
                  section.feature != null && section.geometry.isNotEmpty,
            )
            .take(24))
      _marker(
        section.geometry[section.geometry.length ~/ 2],
        section.feature,
        _label(section.feature),
        () => _showInfo(
          _label(section.feature),
          section.feature,
          section: section,
        ),
      ),
  ];

  Marker _marker(
    LatLng point,
    String? category,
    String label,
    VoidCallback tap,
  ) => Marker(
    point: point,
    width: 44,
    height: 44,
    rotate: true,
    child: Tooltip(
      message: label,
      child: Material(
        type: MaterialType.transparency,
        child: InkResponse(
          onTap: tap,
          radius: 22,
          child: Center(
            child: Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: category == 'stairs' ? const Color(0xffffe8e5) : paper,
                shape: BoxShape.circle,
                border: Border.all(color: ink, width: 1.4),
              ),
              child: Icon(_icon(category), size: 16, color: ink),
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l = strings;
    final route = widget.plan.route;
    return Scaffold(
      backgroundColor: paper,
      body: LayoutBuilder(
        builder: (context, size) => Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              left: 8,
              right: 8,
              top: MediaQuery.paddingOf(context).top + 4,
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
                child: OsmRouteMap(
                  controller: widget.controller,
                  navigation: true,
                  start: route.geometry.first,
                  end: route.geometry.last,
                  route: route.geometry,
                  alternate: widget.compare ? route.shortest : const [],
                  sections: route.sections,
                  extraMarkers: _markers(),
                  position: widget.position,
                  heading: widget.heading,
                  accuracy: widget.accuracy,
                  initialFitPadding: _padding(size.maxHeight, _initialExtent),
                  onCenterChanged: _center,
                  onUserMove: widget.onUserMove,
                  onReady: () {
                    _ready = true;
                    widget.onReady?.call();
                    _center(widget.controller.camera.center);
                  },
                ),
              ),
            ),
            Positioned(
              top: MediaQuery.paddingOf(context).top + 10,
              left: 12,
              right: 12,
              child: Column(
                children: [
                  Row(
                    children: [
                      NavigationControl(
                        label: MaterialLocalizations.of(context)
                            .backButtonTooltip,
                        icon: Icons.arrow_back,
                        onTap: () => Navigator.maybePop(context),
                      ),
                      const Spacer(),
                      NavigationControl(
                        label: l.homeTab,
                        icon: Icons.home_outlined,
                        onTap: () => Navigator.of(context)
                            .pushNamedAndRemoveUntil('/home', (r) => false),
                      ),
                      const SizedBox(width: 7),
                      NavigationControl(
                        label: l.askAssistant,
                        icon: Icons.mic_none,
                        highlighted: true,
                        onTap: widget.onVoiceCommand == null
                            ? () => showVoiceChoice(context)
                            : () => showVoiceCommandPanel(
                                context,
                                onCommand: widget.onVoiceCommand!,
                              ),
                      ),
                      const SizedBox(width: 7),
                      const Material(
                        color: paper,
                        shape: StadiumBorder(),
                        child: SosButton(compact: true),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  widget.banner,
                ],
              ),
            ),
            ValueListenableBuilder<double>(
              valueListenable: _extent,
              builder: (context, extent, child) {
                final bottom = size.maxHeight * extent;
                return Stack(
                  children: [
                    Positioned(
                      bottom: bottom + 4,
                      left: 8,
                      child: const AwaazMapAttribution(),
                    ),
                    if (extent < .57 && widget.remainingDistanceM != null)
                      Positioned(
                        left: 16,
                        bottom: bottom + 29,
                        child: _MapDistanceBadge(
                          distanceM: widget.remainingDistanceM!,
                        ),
                      ),
                    if (extent < .57)
                      Positioned(right: 12, bottom: bottom + 10, child: child!),
                  ],
                );
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ValueListenableBuilder<double>(
                    valueListenable: _rotation,
                    builder: (context, angle, _) => NavigationControl(
                      label: l.navCompass,
                      icon: Icons.navigation,
                      iconRotation: angle * math.pi / 180,
                      onTap: () {
                        if (_ready) widget.controller.rotate(0);
                      },
                    ),
                  ),
                  const SizedBox(height: 5),
                  NavigationControl(
                    label: l.navZoomIn,
                    icon: Icons.add,
                    onTap: () => _zoom(1),
                  ),
                  const SizedBox(height: 5),
                  NavigationControl(
                    label: l.navZoomOut,
                    icon: Icons.remove,
                    onTap: () => _zoom(-1),
                  ),
                  const SizedBox(height: 5),
                  NavigationControl(
                    label: widget.onRecenter == null
                        ? l.navFit
                        : l.navGpsFollow,
                    icon: widget.onRecenter == null
                        ? Icons.fit_screen
                        : Icons.my_location,
                    onTap: widget.onRecenter ?? () => _fit(context),
                  ),
                ],
              ),
            ),
            NotificationListener<DraggableScrollableNotification>(
              onNotification: (notification) {
                final extent = notification.extent;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _extent.value = extent;
                });
                return false;
              },
              child: DraggableScrollableSheet(
                initialChildSize: _initialExtent,
                minChildSize: .22,
                maxChildSize: .80,
                snap: true,
                snapSizes: const [_initialExtent, .55],
                builder: (context, scroll) => Material(
                  color: paper,
                  elevation: 10,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(24),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      Expanded(
                        child: ListView(
                          controller: scroll,
                          padding: EdgeInsets.fromLTRB(
                            16,
                            9,
                            16,
                            widget.primaryAction == null
                                ? 14 + MediaQuery.paddingOf(context).bottom
                                : 10,
                          ),
                          children: [
                            Center(
                              child: Container(
                                width: 36,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: const Color(0xffaaa498),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            widget.summary,
                            for (final child in widget.details)
                              Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: child,
                              ),
                            if (_facilitiesUnavailable)
                              Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: TextButton(
                                  onPressed: () {
                                    if (_ready) {
                                      unawaited(
                                        _loadMarkers(
                                          widget.controller.camera.center,
                                        ),
                                      );
                                    }
                                  },
                                  child: Text(l.facilityLookupFailed),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (widget.primaryAction case final action?)
                        SafeArea(
                          top: false,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 9),
                            child: SizedBox(
                              width: double.infinity,
                              child: action,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _zoom(double amount) {
    if (!_ready) return;
    final camera = widget.controller.camera;
    widget.onUserMove?.call();
    widget.controller.move(
      camera.center,
      (camera.zoom + amount).clamp(8.0, 19.0),
    );
  }
}

class _MapDistanceBadge extends StatelessWidget {
  const _MapDistanceBadge({required this.distanceM});
  final num distanceM;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final kilometres = distanceM >= 1000;
    final number = NumberFormat.decimalPattern(l.localeName)
      ..minimumFractionDigits = 0
      ..maximumFractionDigits = kilometres ? 2 : 0;
    final value = number.format(kilometres ? distanceM / 1000 : distanceM);
    final unit = kilometres ? 'km' : 'm';
    return Semantics(
      label: '${l.remaining} $value $unit',
      excludeSemantics: true,
      child: Material(
        color: const Color(0xffffb500),
        elevation: 3,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: RichText(
            text: TextSpan(
              style: const TextStyle(color: ink),
              children: [
                TextSpan(
                  text: value,
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 19,
                  ),
                ),
                TextSpan(
                  text: ' $unit',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class NavigationControl extends StatelessWidget {
  const NavigationControl({
    super.key,
    required this.label,
    required this.icon,
    this.onTap,
    this.highlighted = false,
    this.iconRotation = 0,
  });
  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool highlighted;
  final double iconRotation;

  @override
  Widget build(BuildContext context) => Material(
    color: highlighted ? gold : paper,
    elevation: 3,
    shape: const CircleBorder(),
    child: IconButton(
      tooltip: label,
      onPressed: onTap,
      color: ink,
      icon: Transform.rotate(angle: iconRotation, child: Icon(icon)),
    ),
  );
}

class RouteAccessDetails extends StatelessWidget {
  const RouteAccessDetails({super.key, required this.route});
  final RouteModel route;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AccessibilityBadge(status: route.accessibilityStatus),
        if (route.verifiedSegments != null)
          Text('${l.navVerifiedSection} · ${route.verifiedSegments}'),
        if (route.sections.isEmpty && route.unknownSegments != null)
          Text('${l.navUnknownSegments} · ${route.unknownSegments}'),
        if (route.stairsPresent == true) Text(l.navStairs),
        if ((route.rampsAvailable ?? 0) > 0)
          Text('${l.navRamps} · ${route.rampsAvailable}'),
        if (route.maxSlopePercent != null)
          Text(
            route.slopeEstimated
                ? l.routeSlopeEstimated(
                    route.maxSlopePercent!.toStringAsFixed(1),
                  )
                : l.routeSlopeMax(route.maxSlopePercent!.toStringAsFixed(1)),
          ),
        if (route.shortestMaxSlopePercent != null &&
            route.maxSlopePercent != null &&
            route.shortestMaxSlopePercent! - route.maxSlopePercent! >= 3)
          Text(
            l.routeSlopeAvoided(
              route.shortestMaxSlopePercent!.toStringAsFixed(0),
            ),
          ),
        if ((route.roughM ?? 0) > 0)
          Text(l.routeRough(route.roughM.toString())),
        if ((route.steepM ?? 0) > 0)
          Text(l.routeSlopeSteep(route.steepM.toString())),
        for (final status in ['verified', 'barrier', 'unknown'])
          if (route.sections.any((section) => section.status == status))
            Row(
              children: [
                Icon(
                  Icons.horizontal_rule,
                  color: OsmRouteMap.sectionColor(status),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(switch (status) {
                    'verified' => l.navVerifiedSection,
                    'barrier' => l.navKnownBarrier,
                    _ => l.navUnverifiedSection,
                  }),
                ),
              ],
            ),
      ],
    );
  }
}
