import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../config/app_theme.dart';
import '../l10n/app_localizations.dart';
import '../models/route_model.dart';
import '../models/user_profile.dart';
import '../models/voice_intent.dart';
import '../providers/app_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/voice_provider.dart';
import '../services/api_service.dart';
import '../services/location_service.dart';
import '../services/navigation_service.dart';
import '../utils/coordinate_utils.dart';
import '../widgets/design.dart';
import '../widgets/directions_layout.dart';
import '../widgets/osm_route_map.dart';
import 'voice_choice.dart';

class DestinationScreen extends StatefulWidget {
  const DestinationScreen({super.key});

  @override
  State<DestinationScreen> createState() => _DestinationScreenState();
}

class _DestinationScreenState extends State<DestinationScreen> {
  final _query = TextEditingController();
  final _map = MapController();
  NavigationPlace? _start, _end;
  List<NavigationPlace> _results = const [];
  bool _pinEnd = false,
      _loading = false,
      _initialized = false,
      _mapReady = false;
  bool _stepFree = false, _wheelchair = false, _avoidSteep = false;
  String? _message;
  AppLocalizations get l10n => AppLocalizations.of(context)!;
  NavigationService get service =>
      NavigationService(context.read<AppProvider>().api);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final argument = ModalRoute.of(context)?.settings.arguments;
    final saved = context.read<AuthProvider>().card?.accessibility;
    final requirements = saved?.requirements ?? const <String>[];
    _wheelchair =
        requirements.contains('wheelchair_accessible') ||
        saved?.aids.contains('wheelchair') == true;
    _stepFree =
        context.read<AppProvider>().preferStepFree ||
        requirements.contains('step_free') ||
        _wheelchair;
    _avoidSteep = requirements.contains('avoid_steep_slopes');
    if (saved == null) {
      unawaited(_loadRequirements());
    }
    if (argument is VoiceIntent) {
      _query.text = argument.destination ?? argument.facilityCategory ?? '';
      _stepFree |= argument.requirements.contains('step_free');
      _wheelchair |= argument.requirements.contains('wheelchair_accessible');
      _avoidSteep |= argument.requirements.contains('avoid_steep_slopes');
    }
  }

  bool _requirementsEdited = false;

  Future<void> _loadRequirements() async {
    final auth = context.read<AuthProvider>();
    try {
      await auth.loadCard();
      if (!mounted || _requirementsEdited) return;
      final saved = auth.card?.accessibility;
      if (saved == null) return;
      setState(() {
        _wheelchair |=
            saved.aids.contains('wheelchair') ||
            saved.requirements.contains('wheelchair_accessible');
        _stepFree |= saved.requirements.contains('step_free') || _wheelchair;
        _avoidSteep |= saved.requirements.contains('avoid_steep_slopes');
      });
    } on ApiException {
      // Routing remains available with the requirements selected on this page.
    }
  }

  @override
  void dispose() {
    _query.dispose();
    _map.dispose();
    super.dispose();
  }

  void _select(NavigationPlace place, {required bool destination}) {
    setState(() {
      _message = null;
      if (destination) {
        _end = place;
        _query.text = place.name;
        _results = const [];
      } else {
        _start = place;
        _pinEnd = true;
      }
    });
  }

  Future<void> _gps() async {
    final label = l10n.navGps;
    final failure = l10n.navGpsUnavailable;
    setState(() {
      _loading = true;
      _message = null;
    });
    try {
      final fix = await const LocationService().current();
      if (!mounted) return;
      if (fix == null ||
          !fix.accuracy.isFinite ||
          fix.accuracy < 0 ||
          fix.accuracy > 60) {
        setState(() => _message = failure);
        return;
      }
      final point = LatLng(fix.latitude, fix.longitude);
      _select(NavigationPlace(label, point), destination: false);
      if (_mapReady) _map.move(point, 17);
    } on Exception {
      if (mounted) setState(() => _message = failure);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _search() async {
    final query = _query.text.trim();
    if (_loading || query.isEmpty) return;
    final failure = l10n.navFailure;
    final noResults = l10n.navNoPlaces;
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _message = null;
      _results = const [];
    });
    try {
      final matches = await service.findPlaces(
        query,
        _start?.point ?? bandraPilot,
      );
      if (!mounted || _query.text.trim() != query) return;
      setState(() {
        _results = matches;
        _message = matches.isEmpty ? noResults : null;
      });
    } on Exception {
      if (mounted) setState(() => _message = failure);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _plan() async {
    final start = _start, end = _end;
    if (start == null || end == null) {
      setState(() => _message = l10n.navSelectPoints);
      return;
    }
    final strings = l10n;
    final failure = strings.navFailure, noRoute = strings.navNoRoute;
    final request = NavigationRequest(
      source: GeoPoint(
        latitude: start.point.latitude,
        longitude: start.point.longitude,
      ),
      destination: GeoPoint(
        latitude: end.point.latitude,
        longitude: end.point.longitude,
      ),
      language: context.read<AppProvider>().locale.toLanguageTag(),
      requirements: FunctionalRequirements(
        stepFree: _stepFree || _wheelchair,
        wheelchairAccessible: _wheelchair,
        avoidSteepSlopes: _avoidSteep,
      ),
    );
    setState(() {
      _loading = true;
      _message = null;
    });
    try {
      final route = await service.requestRoute(request);
      if (!mounted) return;
      if (route.geometry.isEmpty) {
        setState(() => _message = noRoute);
        return;
      }
      unawaited(
        Navigator.pushNamed(
          context,
          '/route-preview',
          arguments: PlannedRoute(route, end, request),
        ),
      );
    } on ApiException catch (error) {
      if (mounted) {
        setState(() => _message = routeFailure(error, strings));
      }
    } on Exception {
      if (mounted) setState(() => _message = failure);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _pilot() {
    const origin = LatLng(19.0563348, 72.8440499);
    const destination = LatLng(19.0561304, 72.840691);
    _select(NavigationPlace(l10n.navPilotOrigin, origin), destination: false);
    _select(
      NavigationPlace(l10n.navPilotDestination, destination),
      destination: true,
    );
    if (_mapReady) {
      _map.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds.fromPoints([origin, destination]),
          padding: const EdgeInsets.all(55),
          maxZoom: 18,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => DirectionsLayout(
    title: l10n.navDirectionsTitle,
    bottom: const MainTabs(selected: 1),
    map: OsmRouteMap(
      controller: _map,
      start: _start?.point,
      end: _end?.point,
      onReady: () {
        if (mounted) setState(() => _mapReady = true);
      },
      onTap: (point) {
        if (!_loading) {
          _select(
            NavigationPlace(l10n.navAtMapPoint, point),
            destination: _pinEnd,
          );
        }
      },
    ),
    action: DirectionAction(
      label: l10n.navFindRoute,
      icon: Icons.alt_route,
      onPressed: _loading ? null : _plan,
    ),
    children: [
      Row(
        children: [
          const Icon(Icons.directions_walk, color: ink),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              l10n.navPilot,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
      if (_loading) const LinearProgressIndicator(),
      if (_message != null)
        Semantics(
          liveRegion: true,
          child: Text(
            _message!,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      TextButton.icon(
        onPressed: _loading ? null : _pilot,
        icon: const Icon(Icons.map_outlined),
        label: Text(l10n.navPilotRoute),
      ),
      DirectionCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.trip_origin),
              title: Text(_start?.name ?? l10n.navTapStart),
              trailing: IconButton(
                tooltip: l10n.navGps,
                onPressed: _loading ? null : _gps,
                icon: const Icon(Icons.my_location),
              ),
            ),
            TextField(
              controller: _query,
              enabled: !_loading,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              onChanged: (_) => setState(() {
                _end = null;
                _results = const [];
                _message = null;
              }),
              decoration: InputDecoration(
                labelText: l10n.destinationLandmark,
                prefixIcon: IconButton(
                  tooltip: l10n.voiceDestination,
                  onPressed: _loading
                      ? null
                      : () async {
                          final changed = await showVoiceEntry(context, _query);
                          if (!mounted || !changed) return;
                          setState(() => _end = null);
                          await _search();
                        },
                  icon: const Icon(Icons.mic_none),
                ),
                suffixIcon: IconButton(
                  tooltip: l10n.navSearch,
                  onPressed: _loading ? null : _search,
                  icon: const Icon(Icons.search),
                ),
              ),
            ),
            for (final place in _results)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.place_outlined),
                title: Text(place.name),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  _select(place, destination: true);
                  if (_mapReady) _map.move(place.point, 17);
                },
              ),
          ],
        ),
      ),
      Text(_pinEnd ? l10n.navPickEnd : l10n.navPickOrigin),
      Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          ChoiceChip(
            label: Text(l10n.navPinStart),
            selected: !_pinEnd,
            onSelected: _loading
                ? null
                : (_) => setState(() => _pinEnd = false),
          ),
          ChoiceChip(
            label: Text(l10n.navPinEnd),
            selected: _pinEnd,
            onSelected: _loading ? null : (_) => setState(() => _pinEnd = true),
          ),
          ActionChip(
            label: Text(l10n.navUseCenter),
            onPressed: _loading || !_mapReady
                ? null
                : () => _select(
                    NavigationPlace(l10n.navAtMapPoint, _map.camera.center),
                    destination: _pinEnd,
                  ),
          ),
        ],
      ),
      DirectionCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.accessRequirements,
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
            Wrap(
              spacing: 8,
              children: [
                FilterChip(
                  label: Text(l10n.stepFreeShort),
                  selected: _stepFree || _wheelchair,
                  onSelected: _loading || _wheelchair
                      ? null
                      : (value) => setState(() {
                          _requirementsEdited = true;
                          _stepFree = value;
                        }),
                ),
                FilterChip(
                  label: Text(l10n.navWalkWheelchair),
                  selected: _wheelchair,
                  onSelected: _loading
                      ? null
                      : (value) => setState(() {
                          _requirementsEdited = true;
                          _wheelchair = value;
                        }),
                ),
                FilterChip(
                  label: Text(l10n.avoidSlopes),
                  selected: _avoidSteep,
                  onSelected: _loading
                      ? null
                      : (value) => setState(() {
                          _requirementsEdited = true;
                          _avoidSteep = value;
                        }),
                ),
              ],
            ),
          ],
        ),
      ),
    ],
  );
}

Future<bool> showVoiceEntry(
  BuildContext context,
  TextEditingController destination,
) async {
  final voice = context.read<VoiceProvider>();
  final accepted = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (_) => const VoiceEntrySheet(),
  );
  final transcript = voice.transcript.trim();
  unawaited(voice.stop());
  if (context.mounted && accepted == true && transcript.isNotEmpty) {
    destination.text = transcript;
    return true;
  }
  return false;
}
