import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../config/app_theme.dart';
import '../l10n/app_localizations.dart';
import '../models/route_model.dart';
import '../providers/app_provider.dart';
import '../providers/voice_provider.dart';
import '../services/api_service.dart';
import '../services/location_service.dart';
import '../services/navigation_service.dart';
import '../utils/coordinate_utils.dart';
import '../utils/route_progress.dart';
import '../widgets/osm_route_map.dart';
import '../widgets/directions_layout.dart';
import '../widgets/voice_consent.dart';
import 'route_preview_screen.dart';

class NavigationScreen extends StatefulWidget {
  const NavigationScreen({super.key});

  @override
  State<NavigationScreen> createState() => _NavigationScreenState();
}

class _NavigationScreenState extends State<NavigationScreen> {
  static const _location = LocationService();
  final _map = MapController();
  StreamSubscription<Position>? _gps;
  PlannedRoute? _plan;
  RouteProgress? _progress;
  LatLng? _point;
  String? _locationError, _routeError;
  bool _initialized = false,
      _follow = true,
      _mapReady = false,
      _planning = false;
  bool _spoken = false;
  bool _tracking = false;
  late VoiceProvider _voice;
  AppLocalizations get l => AppLocalizations.of(context)!;
  RouteModel get _route => _plan!.route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _voice = context.read<VoiceProvider>();
    final plan = ModalRoute.of(context)?.settings.arguments;
    if (plan is PlannedRoute) {
      _plan = plan;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_track());
      });
    }
  }

  @override
  void dispose() {
    unawaited(_gps?.cancel());
    if (_spoken) unawaited(_voice.stop());
    _map.dispose();
    super.dispose();
  }

  Future<void> _track() async {
    if (_tracking) return;
    setState(() {
      _tracking = true;
      _locationError = null;
    });
    final failure = l.navGpsUnavailable;
    try {
      if (!await _location.enable()) {
        if (mounted) setState(() => _locationError = failure);
        return;
      }
      if (!mounted) return;
      await _gps?.cancel();
      if (!mounted) return;
      _gps = _location.watch().listen(
        _update,
        onError: (Object error) {
          if (mounted) setState(() => _locationError = failure);
        },
      );
    } on Exception {
      if (mounted) setState(() => _locationError = failure);
    } finally {
      if (mounted) setState(() => _tracking = false);
    }
  }

  void _update(Position fix) {
    if (!mounted || _progress?.arrived == true) return;
    if (!fix.accuracy.isFinite || fix.accuracy < 0 || fix.accuracy > 60) {
      setState(() => _locationError = l.navGpsWaiting);
      return;
    }
    final point = LatLng(fix.latitude, fix.longitude);
    final previous = _progress;
    final measured = RouteProgress.measure(_route, point, fix.accuracy);
    setState(() {
      _locationError = null;
      _point = point;
      _progress = measured.offRoute && previous != null
          ? RouteProgress(previous.remainingM, previous.step, true, false)
          : measured;
      if (!measured.offRoute) _routeError = null;
    });
    if (_follow && _mapReady) _map.move(point, 17.8);
    if (_spoken &&
        ModalRoute.of(context)?.isCurrent == true &&
        (previous == null ||
            previous.step != measured.step ||
            previous.offRoute != measured.offRoute ||
            measured.arrived)) {
      unawaited(_readDirection());
    }
    if (measured.arrived) unawaited(_gps?.cancel());
  }

  String get _instruction {
    if (_progress?.arrived == true) return l.navArrived;
    if (_progress?.offRoute == true) return l.navOffRoute;
    if (_route.instructions.isEmpty) return l.navNoSteps;
    return _route.instructions[_progress?.step ?? 0].instruction;
  }

  IconData get _directionIcon {
    if (_progress?.arrived == true) return Icons.flag_outlined;
    if (_progress?.offRoute == true) return Icons.alt_route;
    final text = _instruction.toLowerCase();
    if (text.contains('turn slight left')) return Icons.turn_slight_left;
    if (text.contains('turn slight right')) return Icons.turn_slight_right;
    if (text.contains('turn left')) return Icons.turn_left;
    if (text.contains('turn right')) return Icons.turn_right;
    if (text.contains('turn u-turn')) return Icons.u_turn_left;
    if (text.startsWith('use the stairs')) return Icons.stairs;
    if (text.startsWith('use the lift')) return Icons.elevator_outlined;
    return Icons.straight;
  }

  Future<void> _readDirection() async {
    if (!await authorizeVoice(context) || !mounted) return;
    _spoken = true;
    final localized =
        _progress?.arrived == true ||
        _progress?.offRoute == true ||
        _route.instructions.isEmpty;
    await _voice.speak(
      _instruction,
      localized ? Localizations.localeOf(context).toLanguageTag() : 'en-IN',
      instruction: true,
    );
  }

  Future<void> _replan() async {
    final point = _point;
    if (_planning || point == null) return;
    final plan = _plan!;
    final service = NavigationService(context.read<AppProvider>().api);
    final strings = l;
    final noRoute = strings.navNoRoute, failure = strings.navFailure;
    setState(() {
      _planning = true;
      _routeError = null;
    });
    final request = NavigationRequest(
      source: GeoPoint(latitude: point.latitude, longitude: point.longitude),
      destination: plan.request.destination,
      language: plan.request.language,
      requirements: plan.request.requirements,
    );
    try {
      final route = await service.requestRoute(request);
      if (!mounted) return;
      if (route.geometry.isEmpty) {
        setState(() => _routeError = noRoute);
        return;
      }
      setState(() {
        _plan = PlannedRoute(route, plan.destination, request);
        _progress = null;
      });
      _fit();
      if (_spoken) unawaited(_readDirection());
    } on ApiException catch (error) {
      if (mounted) {
        setState(() => _routeError = routeFailure(error, strings));
      }
    } on Exception {
      if (mounted) setState(() => _routeError = failure);
    } finally {
      if (mounted) setState(() => _planning = false);
    }
  }

  void _fit() {
    if (!_mapReady) return;
    _follow = false;
    if (_route.geometry.length == 1) {
      _map.move(_route.geometry.first, 18);
    } else {
      _map.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds.fromPoints(_route.geometry),
          padding: const EdgeInsets.all(44),
          maxZoom: 18,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_plan == null) return MissingRoute(title: l.navigating);
    final remaining = _progress?.remainingM ?? _route.distanceM.toDouble();
    final eta = _route.distanceM <= 0
        ? 0
        : (_route.estimatedDurationMin * remaining / _route.distanceM).ceil();
    final arrived = _progress?.arrived == true;
    final offRoute = _progress?.offRoute == true;
    final status =
        _routeError ??
        _locationError ??
        (arrived || offRoute
            ? null
            : _point == null
            ? l.navGpsWaiting
            : l.navLive);
    return DirectionsLayout(
      title: l.navigating,
      map: Stack(
        fit: StackFit.expand,
        children: [
          OsmRouteMap(
            controller: _map,
            route: _route.geometry,
            start: _route.geometry.first,
            end: _route.geometry.last,
            position: _point,
            onReady: () => _mapReady = true,
            onUserMove: () => _follow = false,
          ),
          Positioned(
            right: 12,
            bottom: 30,
            child: Column(
              children: [
                DirectionMapButton(
                  label: l.navFit,
                  icon: Icons.zoom_out_map,
                  onPressed: _fit,
                ),
                const SizedBox(height: 6),
                DirectionMapButton(
                  label: l.navGpsFollow,
                  icon: Icons.my_location,
                  onPressed: () {
                    _follow = true;
                    if (_mapReady && _point != null) _map.move(_point!, 17.8);
                  },
                ),
              ],
            ),
          ),
        ],
      ),
      action: Row(
        children: [
          Expanded(
            child: NavigationMetric(
              Icons.outlined_flag,
              l.remaining,
              offRoute ? '—' : '${remaining.round()} m',
            ),
          ),
          Expanded(
            child: NavigationMetric(
              Icons.schedule,
              l.arrivalEstimate,
              offRoute ? '—' : '$eta min',
            ),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l.navEnd),
          ),
        ],
      ),
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: gold,
            border: Border.all(color: ink, width: 2),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Icon(_directionIcon, size: 34, color: ink),
              const SizedBox(width: 10),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _plan!.destination.name,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        _instruction,
                        style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 17,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: l.readDirection,
                icon: const Icon(Icons.volume_up_outlined),
                onPressed: _readDirection,
              ),
            ],
          ),
        ),
        if (status != null)
          Semantics(
            liveRegion: true,
            child: Text(
              status,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        if (_planning) const LinearProgressIndicator(),
        if (offRoute && !_planning)
          DirectionAction(
            label: l.navReplan,
            icon: Icons.alt_route,
            onPressed: _replan,
          ),
        if (_locationError != null && !arrived)
          TextButton.icon(
            onPressed: _tracking ? null : _track,
            icon: const Icon(Icons.my_location),
            label: Text(l.navRetryGps),
          ),
        TextButton.icon(
          onPressed: () =>
              Navigator.pushNamed(context, '/route-preview', arguments: _plan),
          icon: const Icon(Icons.layers_outlined),
          label: Text(l.routeDetails),
        ),
      ],
    );
  }
}
