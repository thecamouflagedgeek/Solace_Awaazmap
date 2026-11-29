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
import '../widgets/navigation_map_shell.dart';
import '../widgets/navigation_maneuver.dart';
import 'route_preview_screen.dart';

class NavigationScreen extends StatefulWidget {
  const NavigationScreen({super.key, this.location = const LocationService()});
  final LocationService location;

  @override
  State<NavigationScreen> createState() => _NavigationScreenState();
}

class _NavigationScreenState extends State<NavigationScreen>
    with SingleTickerProviderStateMixin {
  late final _cameraMotion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 430),
  );
  double? _accuracy, _heading;
  int _offRouteFixes = 0;
  DateTime? _lastReplan;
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
    _cameraMotion.dispose();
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
      if (!await widget.location.enable()) {
        if (mounted) setState(() => _locationError = failure);
        return;
      }
      if (!mounted) return;
      await _gps?.cancel();
      if (!mounted) return;
      _gps = widget.location.watch().listen(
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

  VoidCallback? _cameraTick;

  void _followPoint(LatLng point) {
    if (!_mapReady) return;
    final from = _map.camera.center, zoom = _map.camera.zoom;
    _cameraMotion.stop();
    if (_cameraTick case final previous?) {
      _cameraMotion.removeListener(previous);
    }
    void move() {
      if (!_follow || !mounted) return;
      final t = Curves.easeOutCubic.transform(_cameraMotion.value);
      _map.move(
        LatLng(
          from.latitude + (point.latitude - from.latitude) * t,
          from.longitude + (point.longitude - from.longitude) * t,
        ),
        zoom + (17.5 - zoom) * t,
        offset: const Offset(0, -32),
      );
    }

    _cameraTick = move;
    _cameraMotion.addListener(move);
    unawaited(
      _cameraMotion.forward(from: 0).orCancel.catchError((Object _) {}),
    );
  }

  void _update(Position fix) {
    if (!mounted || _progress?.arrived == true) return;
    if (!fix.latitude.isFinite || !fix.longitude.isFinite) return;
    final point = LatLng(fix.latitude, fix.longitude);
    final accurate =
        fix.accuracy.isFinite && fix.accuracy >= 0 && fix.accuracy <= 60;
    final previousPosition = _point;
    final measuredHeading =
        fix.heading.isFinite &&
            fix.heading >= 0 &&
            fix.heading <= 360 &&
            fix.speed >= .6
        ? fix.heading
        : null;
    final derivedHeading =
        measuredHeading == null &&
            accurate &&
            previousPosition != null &&
            const Distance()(previousPosition, point) > 8
        ? const Distance().bearing(previousPosition, point)
        : null;
    final previous = _progress;
    final measured = accurate
        ? RouteProgress.measure(_route, point, fix.accuracy)
        : null;
    setState(() {
      _locationError = accurate ? null : l.navGpsWaiting;
      _point = point;
      _accuracy = fix.accuracy.isFinite && fix.accuracy > 0
          ? fix.accuracy
          : null;
      if (accurate) _heading = measuredHeading ?? derivedHeading ?? _heading;
      if (measured != null) {
        _progress = measured.offRoute && previous != null
            ? RouteProgress(previous.remainingM, previous.step, true, false)
            : measured;
        if (!measured.offRoute) _routeError = null;
      }
    });
    if (accurate && _follow) _followPoint(point);
    if (measured == null) {
      _offRouteFixes = 0;
      return;
    }
    if (_spoken &&
        ModalRoute.of(context)?.isCurrent == true &&
        (previous == null ||
            previous.step != measured.step ||
            previous.offRoute != measured.offRoute ||
            measured.arrived)) {
      unawaited(_readDirection(ask: false));
    }
    if (measured.arrived) {
      unawaited(_gps?.cancel());
      return;
    }
    _offRouteFixes = measured.offRoute ? _offRouteFixes + 1 : 0;
    if (_offRouteFixes >= 3 &&
        !_planning &&
        ModalRoute.of(context)?.isCurrent == true &&
        (_lastReplan == null ||
            DateTime.now().difference(_lastReplan!) >=
                const Duration(seconds: 30))) {
      unawaited(_replan());
    }
  }

  RouteInstruction? get _leg => _route.instructions.isEmpty
      ? null
      : _route.instructions[_progress?.step ?? 0];

  String get _instruction {
    if (_progress?.arrived == true) return l.navArrived;
    if (_progress?.offRoute == true) return l.navOffRoute;
    return _leg?.display(l, remaining: _progress?.stepRemainingM) ??
        l.navNoSteps;
  }

  IconData get _directionIcon {
    if (_progress?.arrived == true) return Icons.flag_outlined;
    if (_progress?.offRoute == true) return Icons.alt_route;
    return _leg?.icon ?? Icons.straight;
  }

  Future<void> _readDirection({bool ask = true}) async {
    if (ask) setState(() => _spoken = true);
    final english =
        _progress?.arrived != true &&
        _progress?.offRoute != true &&
        _leg != null &&
        _leg?.action == null;
    await _voice.speak(
      _instruction,
      english ? 'en-IN' : Localizations.localeOf(context).toLanguageTag(),
      instruction: true,
    );
  }

  void _toggleSpeech() {
    if (_spoken) {
      setState(() => _spoken = false);
      unawaited(_voice.stopSpeaking());
    } else {
      unawaited(_readDirection());
    }
  }

  Future<void> _replan() async {
    final point = _point;
    if (_planning || point == null || (_accuracy ?? 999) > 60) return;
    _lastReplan = DateTime.now();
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
      _offRouteFixes = 0;
      if (_follow) _followPoint(point);
      if (_spoken) unawaited(_readDirection(ask: false));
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

  @override
  Widget build(BuildContext context) {
    if (_plan == null || _route.geometry.isEmpty) {
      return MissingRoute(title: l.navigating);
    }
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
    return NavigationMapShell(
      remainingDistanceM: offRoute ? null : remaining,
      plan: _plan!,
      controller: _map,
      position: _point,
      accuracy: _accuracy,
      heading: _heading,
      onReady: () {
        _mapReady = true;
        if (_point case final point? when _follow) _followPoint(point);
      },
      onUserMove: () {
        _follow = false;
        _cameraMotion.stop();
      },
      onRecenter: () {
        _follow = true;
        if (_point case final point?) {
          _followPoint(point);
        } else {
          unawaited(_track());
        }
      },
      banner: Material(
        color: ink,
        elevation: 6,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
          child: Row(
            children: [
              Container(
                width: 50,
                height: 50,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: gold,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(_directionIcon, size: 31, color: ink),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _plan!.destination.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: gold,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        _instruction,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                color: Colors.white,
                tooltip: l.readDirection,
                onPressed: _readDirection,
                icon: const Icon(Icons.volume_up_outlined),
              ),
            ],
          ),
        ),
      ),
      summary: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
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
            ],
          ),
          if (status != null || _planning)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Semantics(
                liveRegion: true,
                child: Text(_planning ? l.navUpdatingRoute : status!),
              ),
            ),
          Row(
            children: [
              IconButton(
                tooltip: _spoken ? l.navVoiceOff : l.navVoiceOn,
                onPressed: _toggleSpeech,
                icon: Icon(
                  _spoken ? Icons.volume_up_rounded : Icons.volume_off_outlined,
                ),
              ),
              if (offRoute && !_planning)
                Expanded(
                  child: TextButton(
                    onPressed: _replan,
                    child: Text(l.navReplan),
                  ),
                ),
              const Spacer(),
              OutlinedButton(
                onPressed: () => Navigator.pop(context),
                child: Text(l.navEnd),
              ),
            ],
          ),
        ],
      ),
      details: [
        if (_locationError != null && !arrived)
          TextButton.icon(
            onPressed: _tracking ? null : _track,
            icon: const Icon(Icons.my_location),
            label: Text(l.navRetryGps),
          ),
        RouteAccessDetails(route: _route),
        TextButton.icon(
          onPressed: () => Navigator.pushNamed(context, '/journey-sharing'),
          icon: const Icon(Icons.share_outlined),
          label: Text(l.journeySharing),
        ),
      ],
    );
  }
}
