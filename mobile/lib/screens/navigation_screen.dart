import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../config/app_theme.dart';
import '../l10n/app_localizations.dart';
import '../models/route_model.dart';
import '../models/user_profile.dart';
import '../models/voice_intent.dart';
import '../providers/app_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/journey_provider.dart';
import 'journey_sharing_screen.dart';
import '../providers/voice_provider.dart';
import '../services/api_service.dart';
import '../services/location_service.dart';
import '../services/navigation_service.dart';
import '../utils/coordinate_utils.dart';
import '../utils/route_progress.dart';
import '../widgets/navigation_map_shell.dart';
import '../widgets/navigation_maneuver.dart';
import '../widgets/voice_command_panel.dart';
import 'route_preview_screen.dart';

class NavigationScreen extends StatefulWidget {
  const NavigationScreen({super.key, this.location = const LocationService()});
  final LocationService location;

  @override
  State<NavigationScreen> createState() => _NavigationScreenState();
}

class _NavigationScreenState extends State<NavigationScreen>
    with TickerProviderStateMixin {
  late final _cameraMotion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 430),
  );
  late final _simulationMotion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2500),
  );
  double? _accuracy, _heading;
  int _offRouteFixes = 0;
  LatLng? _movementAnchor;
  DateTime? _lastMovement, _lastSafetyPrompt;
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
  bool _simulationActive = false, _simulationFinished = false;
  bool _simulationPaused = false;
  bool _arrivalDialogShown = false;
  List<double> _routeCumulativeM = const [];
  double _simulationMeters = 0, _simulationFromM = 0, _simulationToM = 0;
  LatLng? _simulatedPoint;
  double? _simulatedHeading;
  RouteProgress? _simulatedProgress;
  DateTime? _lastSimulationPaint;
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
        if (!mounted) return;
        _startSimulation();
        unawaited(_track());
      });
    }
  }

  @override
  void dispose() {
    unawaited(_gps?.cancel());
    _simulationMotion.dispose();
    if (_spoken) unawaited(_voice.stopSpeaking());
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
    if (_simulationActive) {
      // Real GPS remains the only source sent to a live shared journey.
      // The animated presentation marker and its progress stay local.
      final accurate =
          fix.accuracy.isFinite && fix.accuracy >= 0 && fix.accuracy <= 60;
      final sharing = context.read<JourneyProvider>();
      if (accurate && sharing.matches(_plan!.request.destination)) {
        final physicalProgress = RouteProgress.measure(
          _route,
          LatLng(fix.latitude, fix.longitude),
          fix.accuracy,
        );
        _offRouteFixes = physicalProgress.offRoute ? _offRouteFixes + 1 : 0;
        _publishJourney(fix, physicalProgress);
      }
      return;
    }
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
    _publishJourney(fix, measured);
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
      : _route.instructions[(_simulationActive
                ? _simulatedProgress?.step
                : _progress?.step) ??
            0];

  RouteProgress? get _visibleProgress =>
      _simulationActive ? _simulatedProgress : _progress;

  void _startSimulation() {
    final points = _route.geometry;
    if (points.length < 2) return;
    var total = 0.0;
    final cumulative = <double>[0];
    for (var index = 1; index < points.length; index++) {
      total += const Distance().as(
        LengthUnit.Meter,
        points[index - 1],
        points[index],
      );
      cumulative.add(total);
    }
    if (total <= 0) return;
    _routeCumulativeM = cumulative;
    final first = points.first;
    _simulationMotion.stop();
    _simulationMotion
      ..removeListener(_animateSimulationFrame)
      ..removeStatusListener(_onSimulationStatus)
      ..addListener(_animateSimulationFrame)
      ..addStatusListener(_onSimulationStatus);
    _simulationMeters = 0;
    _simulationFromM = 0;
    _simulationToM = 0;
    _simulationFinished = false;
    _simulationPaused = false;
    _arrivalDialogShown = false;
    setState(() {
      _simulationActive = true;
      _simulatedPoint = first;
      _simulatedHeading = _bearingAt(0);
      _simulatedProgress = _measureSimulatedProgress(0);
      _spoken = true;
    });
    if (_mapReady) _followSimulatedPoint(first);
    unawaited(_readDirection(ask: false));
    _advanceSimulation();
  }

  void _onSimulationStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed &&
        _simulationActive &&
        !_simulationFinished) {
      _advanceSimulation();
    }
  }

  void _advanceSimulation() {
    if (!_simulationActive || _simulationFinished || _simulationPaused) return;
    final total = _routeCumulativeM.last;
    final etaSeconds = (_route.estimatedDurationMin * 60).toDouble();
    final suggestedStep = etaSeconds > 0
        ? _route.distanceM.toDouble() / etaSeconds * 2.5
        : 12.0;
    _simulationFromM = _simulationMeters;
    _simulationToM = (math.min(
      total,
      _simulationMeters + suggestedStep.clamp(6.0, 32.0),
    )).toDouble();
    _simulationMotion.forward(from: 0);
  }

  Future<void> _handleVoiceCommand(
    VoiceIntent command,
    String transcript,
  ) async {
    final language = Localizations.localeOf(context).toLanguageTag();
    final sharing = context.read<JourneyProvider>();
    switch (command.intent) {
      case IntentType.navigate:
      case IntentType.routeQuery:
        final current = _point;
        final destination = command.destination?.trim();
        if (current == null ||
            (_accuracy ?? 999) > 60 ||
            destination == null ||
            destination.isEmpty) {
          await _voice.speak(
            'I need a current GPS fix and a clear destination to plan the new route.',
            language,
          );
          return;
        }
        try {
          final service = NavigationService(context.read<AppProvider>().api);
          final matches = await service.findPlaces(
            destination,
            current,
            transit: false,
          );
          if (!mounted) return;
          final exact = matches
              .where(
                (place) =>
                    place.name.toLowerCase() == destination.toLowerCase(),
              )
              .toList();
          if (matches.isEmpty || (matches.length > 1 && exact.length != 1)) {
            await _voice.speak(
              'I found no single clear match for $destination. Please choose a result in the route planner.',
              language,
            );
            return;
          }
          final place = exact.isEmpty ? matches.first : exact.single;
          final request = NavigationRequest(
            source: GeoPoint(
              latitude: current.latitude,
              longitude: current.longitude,
            ),
            destination: GeoPoint(
              latitude: place.point.latitude,
              longitude: place.point.longitude,
            ),
            language: language,
            requirements: _plan!.request.requirements,
          );
          final route = await service.requestRoute(request);
          if (!mounted) return;
          if (route.geometry.isEmpty) {
            await _voice.speak(l.navNoRoute, language);
            return;
          }
          if (_simulationActive) {
            _simulationMotion.stop();
            setState(() => _simulationActive = false);
          }
          await Navigator.pushNamed(
            context,
            '/route-preview',
            arguments: PlannedRoute(
              route,
              place,
              request,
              voiceInitiated: true,
            ),
          );
        } catch (_) {
          if (mounted) await _voice.speak(l.navFailure, language);
        }
        return;
      case IntentType.emergencySos:
        await Navigator.pushNamed(context, '/sos');
        return;
      case IntentType.medicalId:
        await Navigator.pushNamed(context, '/profile');
        return;
      case IntentType.findTransport:
        await Navigator.pushNamed(context, '/transport', arguments: command);
        return;
      case IntentType.getNavigationStatus:
        final place = _simulationActive
            ? 'You are viewing the simulated route; this is not your physical location.'
            : _point == null
            ? 'Your current GPS location is unavailable.'
            : 'Your GPS position is ${_point!.latitude.toStringAsFixed(4)}, ${_point!.longitude.toStringAsFixed(4)}.';
        await _voice.speak(
          '$place ${_visibleProgress?.remainingM.round() ?? _route.distanceM.round()} metres remain. Next instruction: $_instruction',
          language,
          instruction: true,
        );
        return;
      case IntentType.repeatInstruction:
        if (!await _voice.repeatInstruction()) await _readDirection();
        return;
      case IntentType.pauseNavigation:
        if (_simulationActive && !_simulationFinished) {
          _simulationPaused = true;
          _simulationMotion.stop();
          await _voice.speak('Navigation simulation paused.', language);
        } else {
          setState(() => _spoken = false);
          await _voice.stopSpeaking();
          await _voice.speak(
            'Spoken guidance paused. GPS tracking continues.',
            language,
          );
        }
        return;
      case IntentType.resumeNavigation:
        if (_simulationPaused) {
          _simulationPaused = false;
          _advanceSimulation();
          await _voice.speak('Navigation simulation resumed.', language);
        } else {
          if (!_simulationActive) {
            setState(() => _spoken = true);
            await _readDirection(ask: false);
          } else {
            await _voice.speak('Navigation is already running.', language);
          }
        }
        return;
      case IntentType.changeRoute:
        if (command.accessibilityFeature == 'entrance_barrier') {
          await _voice.speak(
            'I have not saved that entrance as a verified map barrier. The routing service cannot exclude this specific entrance yet. Say find another accessible route to recalculate using current map data.',
            language,
          );
          return;
        }
        if (_point == null || (_accuracy ?? 999) > 60) {
          await _voice.speak(l.navGpsWaiting, language);
        } else {
          await _replan(command);
        }
        return;
      case IntentType.queryRouteAccessibility:
        final text = _route.stairsPresent == true
            ? 'The route data marks stairs on this route. Check the accessibility details for their location.'
            : _route.stairsPresent == false
            ? 'The route data does not report stairs, but accessibility details may be incomplete.'
            : 'The routing service has no verified stair information for this route.';
        await _voice.speak(text, language);
        return;
      case IntentType.findFacility:
      case IntentType.findAccessibleFacility:
        await Navigator.pushNamed(context, '/facilities', arguments: command);
        return;
      case IntentType.sendCheckIn:
        final outcome = await recordAndShareSafetyCheckIn(context);
        await _voice.speak(
          !outcome.recorded
              ? 'I could not record your safety check-in.'
              : outcome.whatsappOpened
              ? 'Your safety check-in was recorded. WhatsApp opened a message to ${outcome.contactName}; tap Send to notify them.'
              : outcome.shareSheetOpened
              ? 'Your safety check-in was recorded. Choose WhatsApp and a contact in the share sheet, then tap Send.'
              : 'Your safety check-in was recorded, but no message was sent. Add or select an emergency contact and try again.',
          language,
        );
        return;
      case IntentType.reportDelay:
        if (!sharing.isActive) {
          await _voice.speak(
            'There is no active journey share to report a delay on.',
            language,
          );
        } else {
          await sharing.alert('late');
          if (!mounted) return;
          final shared = await shareJourneyLink(
            context,
            status: command.contact == null
                ? 'I am running late.'
                : 'I am running late, ${command.contact}.',
          );
          await _voice.speak(
            shared
                ? 'The journey service recorded the delay. The system share sheet opened; choose ${command.contact ?? 'a contact'} and confirm to send. Delivery is not yet confirmed.'
                : 'The journey service recorded the delay, but the share sheet could not be opened.',
            language,
          );
        }
        return;
      case IntentType.requestAssistance:
        if (!sharing.isActive) {
          await _voice.speak(
            'There is no active journey share to attach an assistance alert to. Use SOS for emergency help.',
            language,
          );
        } else {
          await sharing.alert('assistance');
          await _voice.speak(
            'The journey service confirmed your assistance alert.',
            language,
          );
        }
        return;
      case IntentType.getSharingStatus:
        final status = sharing.isActive
            ? 'Your location is being shared through an active journey.'
            : 'There is no active journey share.';
        await _voice.speak(status, language);
        return;
      case IntentType.stopJourneySharing:
        if (sharing.isActive) {
          await sharing.end();
          await _voice.speak('Journey sharing has ended.', language);
        } else {
          await _voice.speak(
            'There is no active journey sharing session.',
            language,
          );
        }
        return;
      case IntentType.shareJourney:
        final auth = context.read<AuthProvider>();
        if (auth.card == null) await auth.loadCard();
        if (!mounted) return;
        final requested = command.contact?.trim().toLowerCase() ?? '';
        final contacts = auth.card?.contacts ?? const [];
        final matches = contacts
            .where(
              (person) =>
                  person.name.toLowerCase() == requested ||
                  person.relationship.toLowerCase() == requested,
            )
            .toList();
        if (matches.length != 1) {
          await _voice.speak(
            matches.isEmpty
                ? 'I could not find that name in your saved trusted contacts.'
                : 'More than one saved contact matches. Please choose one in the sharing controls.',
            language,
          );
          return;
        }
        final person = matches.single;
        final confirmed = await requestVoiceConfirmation(
          context,
          'Share your live location with ${person.name} until you reach ${_plan!.destination.name}?',
        );
        if (!confirmed || !mounted) return;
        if (sharing.isActive && sharing.value != null) {
          await sharing.updateContacts(
            {...sharing.value!.contactIds, person.id}.toList(),
          );
        } else {
          await sharing.start(
            _plan!.request.destination,
            _plan!.destination.name,
            [person.id],
            false,
            originName: 'Route origin',
            routeGeometry: _route.geometry
                .map(
                  (point) => GeoPoint(
                    latitude: point.latitude,
                    longitude: point.longitude,
                  ),
                )
                .toList(),
            remainingM:
                _visibleProgress?.remainingM ?? _route.distanceM.toDouble(),
            etaMinutes: _route.estimatedDurationMin.ceil(),
          );
        }
        if (!mounted) return;
        final shareSheetOpened = await shareJourneyLink(context);
        await _voice.speak(
          shareSheetOpened
              ? 'The journey service confirmed sharing is active with ${person.name}. The system share sheet opened; choose an app and confirm there to send the temporary link. Delivery is not yet confirmed.'
              : 'The journey service confirmed sharing is active with ${person.name}, but the system share sheet could not be opened.',
          language,
        );
        return;
      case IntentType.stopNavigation:
        await _endNavigation();
        return;
      default:
        await _voice.speak(l.voiceClarifyCommand, language);
    }
  }

  void _animateSimulationFrame() {
    if (!_simulationActive || !mounted) return;
    final eased = Curves.easeInOutCubic.transform(_simulationMotion.value);
    final distance =
        _simulationFromM + (_simulationToM - _simulationFromM) * eased;
    final point = _pointAtDistance(distance);
    final heading = _bearingAt(distance);
    final progress = _measureSimulatedProgress(distance);
    final previousStep = _simulatedProgress?.step;
    final previousArrival = _simulatedProgress?.arrived ?? false;
    _simulationMeters = distance;
    _simulatedPoint = point;
    _simulatedHeading = heading;
    _simulatedProgress = progress;
    if (_follow) _followSimulatedPoint(point);
    final now = DateTime.now();
    if (_lastSimulationPaint == null ||
        now.difference(_lastSimulationPaint!) >=
            const Duration(milliseconds: 33) ||
        _simulationMotion.isCompleted) {
      _lastSimulationPaint = now;
      setState(() {});
    }
    if (_spoken &&
        (previousStep != progress.step ||
            previousArrival != progress.arrived)) {
      unawaited(_readDirection(ask: false));
    }
    if (_simulationMeters >= _routeCumulativeM.last - .01) {
      _finishSimulation();
    }
  }

  LatLng _pointAtDistance(double meters) {
    final points = _route.geometry;
    final target = meters.clamp(0.0, _routeCumulativeM.last).toDouble();
    var low = 1, high = _routeCumulativeM.length - 1;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (_routeCumulativeM[middle] < target) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    final startM = _routeCumulativeM[low - 1];
    final segmentM = _routeCumulativeM[low] - startM;
    final fraction = segmentM <= 0 ? 0.0 : (target - startM) / segmentM;
    final start = points[low - 1], end = points[low];
    return LatLng(
      start.latitude + (end.latitude - start.latitude) * fraction,
      start.longitude + (end.longitude - start.longitude) * fraction,
    );
  }

  RouteProgress _measureSimulatedProgress(double meters) {
    final total = _routeCumulativeM.last;
    final ratio = total <= 0 ? 1.0 : (meters / total).clamp(0.0, 1.0);
    final steps = _route.instructions;
    final legsTotal = steps.fold<num>(0, (sum, step) => sum + step.distanceM);
    final covered = legsTotal * ratio;
    var boundary = 0.0;
    var stepIndex = 0;
    while (stepIndex < steps.length - 1 &&
        covered >= boundary + steps[stepIndex].distanceM) {
      boundary += steps[stepIndex].distanceM;
      stepIndex++;
    }
    final arrived = ratio >= 1;
    final stepRemaining = steps.isEmpty || arrived
        ? null
        : math
              .max(0, boundary + steps[stepIndex].distanceM - covered)
              .toDouble();
    final remaining = _route.distanceM.toDouble() * (1 - ratio);
    return RouteProgress(
      arrived ? 0 : remaining,
      stepIndex,
      false,
      arrived,
      stepRemainingM: stepRemaining,
    );
  }

  double _bearingAt(double meters) {
    final total = _routeCumulativeM.isEmpty ? 0 : _routeCumulativeM.last;
    final here = _pointAtDistance(meters);
    if (meters < total - .5) {
      return const Distance().bearing(here, _pointAtDistance(meters + 1));
    }
    return const Distance().bearing(_pointAtDistance(total - 1), here);
  }

  void _followSimulatedPoint(LatLng point) {
    if (!_mapReady || !_follow) return;
    _map.move(
      point,
      _map.camera.zoom < 16.5 ? 16.5 : _map.camera.zoom,
      offset: const Offset(0, -32),
    );
  }

  void _finishSimulation() {
    if (_simulationFinished) return;
    _simulationFinished = true;
    _simulatedPoint = _route.geometry.last;
    _simulationMeters = _routeCumulativeM.last;
    _simulatedProgress = _measureSimulatedProgress(_routeCumulativeM.last);
    setState(() {});
    if (!_arrivalDialogShown) {
      _arrivalDialogShown = true;
      unawaited(_showSimulationArrival());
    }
  }

  Future<void> _showSimulationArrival() async {
    final end = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => AlertDialog(
        title: Text(l.navArrived),
        content: Text(l.navSimulationArrival(_plan!.destination.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(l.navStayOnMap),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(l.navEnd),
          ),
        ],
      ),
    );
    if (mounted && end == true) await _endNavigation();
  }

  void _stopSimulation() {
    _simulationMotion.stop();
  }

  Future<void> _endNavigation() async {
    _stopSimulation();
    await _voice.stopSpeaking();
    if (!mounted) return;
    final sharing = context.read<JourneyProvider>();
    if (sharing.matches(_plan!.request.destination)) {
      await endJourneySharing(context);
    }
    if (!mounted) return;
    Navigator.pop(context);
    if (!mounted) return;
    Navigator.pop(context);
  }

  void _publishJourney(Position fix, RouteProgress progress) {
    final sharing = context.read<JourneyProvider>();
    final plan = _plan;
    if (plan == null || !sharing.matches(plan.request.destination)) return;
    final distance = _route.distanceM;
    final remaining = progress.remainingM;
    unawaited(
      sharing.update(
        GeoPoint(
          latitude: fix.latitude,
          longitude: fix.longitude,
          accuracyM: fix.accuracy,
        ),
        {
          'remaining_m': progress.offRoute ? null : remaining,
          'eta_minutes': progress.offRoute || distance <= 0
              ? null
              : (_route.estimatedDurationMin * remaining / distance).ceil(),
          'progress': progress.offRoute || distance <= 0
              ? null
              : (100 * (1 - remaining / distance)).round().clamp(0, 100),
          'barrier': _route.sections.any(
            (section) => section.status == 'barrier',
          ),
        },
      ),
    );
    if (ModalRoute.of(context)?.isCurrent != true) return;
    if (progress.arrived) {
      unawaited(_confirmSharedArrival());
      return;
    }
    final now = DateTime.now();
    final point = LatLng(fix.latitude, fix.longitude);
    if (_movementAnchor == null ||
        const Distance().as(LengthUnit.Meter, _movementAnchor!, point) > 35) {
      _movementAnchor = point;
      _lastMovement = now;
    }
    final paused =
        now.difference(_lastMovement ?? now) > const Duration(minutes: 3);
    final promptDue =
        _lastSafetyPrompt == null ||
        now.difference(_lastSafetyPrompt!) > const Duration(minutes: 5);
    if (promptDue && (paused || (progress.offRoute && _offRouteFixes >= 2))) {
      _lastSafetyPrompt = now;
      unawaited(journeyCheckIn(context));
    }
  }

  Future<void> _confirmSharedArrival() async {
    final arrived = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Have you arrived?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Keep sharing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Confirm arrival'),
          ),
        ],
      ),
    );
    if (!mounted || arrived != true) return;
    await endJourneySharing(context);
    if (mounted && context.read<JourneyProvider>().value == null) {
      await shareArrival(context);
    }
  }

  String get _instruction {
    if (_visibleProgress?.arrived == true) return l.navArrived;
    if (_visibleProgress?.offRoute == true) return l.navOffRoute;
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
        _visibleProgress?.arrived != true &&
        _visibleProgress?.offRoute != true &&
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

  Future<void> _replan([VoiceIntent? command]) async {
    final point = _point;
    if (_planning || point == null || (_accuracy ?? 999) > 60) return;
    final restartSimulation = _simulationActive;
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
      requirements: FunctionalRequirements(
        stepFree:
            plan.request.requirements.stepFree ||
            command?.requirements.contains('step_free') == true ||
            command?.requirements.contains('avoid_stairs') == true,
        wheelchairAccessible:
            plan.request.requirements.wheelchairAccessible ||
            command?.requirements.contains('wheelchair_accessible') == true,
        avoidSteepSlopes:
            plan.request.requirements.avoidSteepSlopes ||
            command?.requirements.contains('avoid_steep_slopes') == true,
      ),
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
      if (restartSimulation) {
        _startSimulation();
      } else {
        if (_follow) _followPoint(point);
        if (_spoken) unawaited(_readDirection(ask: false));
      }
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
    final progress = _visibleProgress;
    final remaining = progress?.remainingM ?? _route.distanceM.toDouble();
    final eta = _route.distanceM <= 0
        ? 0
        : (_route.estimatedDurationMin * remaining / _route.distanceM).ceil();
    final progressPercent = _route.distanceM <= 0
        ? 0
        : ((1 - remaining / _route.distanceM) * 100).round().clamp(0, 100);
    final arrived = progress?.arrived == true;
    final offRoute = progress?.offRoute == true;
    final visiblePoint = _simulationActive ? _simulatedPoint : _point;
    final status =
        _routeError ??
        _locationError ??
        (arrived || offRoute
            ? null
            : _point == null
            ? l.navGpsWaiting
            : l.navLive);
    return NavigationMapShell(
      onVoiceCommand: _handleVoiceCommand,
      remainingDistanceM: offRoute ? null : remaining,
      plan: _plan!,
      controller: _map,
      position: visiblePoint,
      accuracy: _simulationActive ? null : _accuracy,
      heading: _simulationActive ? _simulatedHeading : _heading,
      onReady: () {
        _mapReady = true;
        if (_simulationActive) {
          if (_simulatedPoint case final point?) _followSimulatedPoint(point);
        } else if (_point case final point? when _follow) {
          _followPoint(point);
        }
      },
      onUserMove: () {
        _follow = false;
        _cameraMotion.stop();
      },
      onRecenter: () {
        _follow = true;
        if (_simulationActive) {
          if (_simulatedPoint case final point?) _followSimulatedPoint(point);
        } else if (_point case final point?) {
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
          if (_simulationActive)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xffffedbd),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xffd69a00)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.science_outlined, size: 17, color: ink),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      l.navSimulationDisclosure,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        letterSpacing: .25,
                      ),
                    ),
                  ),
                ],
              ),
            ),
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
          if (_simulationActive)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: progressPercent / 100,
                        minHeight: 7,
                        color: gold,
                        backgroundColor: const Color(0xffe8dfcf),
                        semanticsLabel: l.navRouteProgress('$progressPercent'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    l.navRouteProgress('$progressPercent'),
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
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
              OutlinedButton(onPressed: _endNavigation, child: Text(l.navEnd)),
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
