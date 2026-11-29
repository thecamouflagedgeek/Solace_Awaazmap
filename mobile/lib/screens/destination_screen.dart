import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../config/app_theme.dart';
import '../l10n/app_localizations.dart';
import '../models/route_model.dart';
import '../models/transit_model.dart';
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
  final _from = TextEditingController();
  final _query = TextEditingController();
  final _fromFocus = FocusNode(), _toFocus = FocusNode();
  final _map = MapController();
  Timer? _debounce;
  final _bannerKey = GlobalKey();
  String? _shownMessage;
  (LatLng?, LatLng?)? _mapKey;
  Widget? _mapCache;
  NavigationPlace? _start, _end;
  List<NavigationPlace> _results = const [];
  bool _pinEnd = false,
      _loading = false,
      _searching = false,
      _resultsForStart = false,
      _initialized = false,
      _mapReady = false;
  bool _stepFree = false, _wheelchair = false, _avoidSteep = false;
  bool _transit = false;

  /// Plan errors: a banner ABOVE the boxes. It is never changed while the user types, because a
  /// layout shift above a focused box closes the keyboard.
  String? _message;

  /// Search feedback (no match, lookup failed): shown BELOW the boxes so typing never shifts them.
  String? _hint;
  AppLocalizations get l10n => AppLocalizations.of(context)!;
  NavigationService get service =>
      NavigationService(context.read<AppProvider>().api);

  @override
  void initState() {
    super.initState();
    _fromFocus.addListener(_focusChanged);
    _toFocus.addListener(_focusChanged);
  }

  void _focusChanged() {
    if (!mounted) return;
    setState(() {
      if (_fromFocus.hasFocus) _pinEnd = false;
      if (_toFocus.hasFocus) _pinEnd = true;
      _results = const [];
    });
  }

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
    _debounce?.cancel();
    _fromFocus.dispose();
    _toFocus.dispose();
    _from.dispose();
    _query.dispose();
    _map.dispose();
    super.dispose();
  }

  void _select(NavigationPlace place, {required bool destination}) {
    setState(() {
      _hint = null;
      _results = const [];
      if (destination) {
        _end = place;
        _query.text = place.name;
      } else {
        _start = place;
        _from.text = place.name;
        _pinEnd = true;
      }
    });
  }

  void _swap() {
    _debounce?.cancel();
    setState(() {
      final start = _start, from = _from.text;
      _start = _end;
      _end = start;
      _from.text = _query.text;
      _query.text = from;
      _results = const [];
      _message = null;
      _hint = null;
    });
  }

  /// After choosing a suggestion: jump to the destination box if it is empty,
  /// otherwise close the keyboard so the map is visible.
  void _afterPick({required bool wasStart}) {
    if (wasStart && _end == null && _query.text.trim().isEmpty) {
      _toFocus.requestFocus();
    } else {
      FocusScope.of(context).unfocus();
      if (_message != null) setState(() => _message = null);
    }
  }

  Future<void> _gps() async {
    final label = l10n.navYourLocation;
    final failure = l10n.navGpsUnavailable;
    setState(() {
      _loading = true;
      _hint = null;
    });
    try {
      final fix = await const LocationService().current();
      if (!mounted) return;
      if (fix == null ||
          !fix.accuracy.isFinite ||
          fix.accuracy < 0 ||
          fix.accuracy > 60) {
        setState(() => _hint = failure);
        return;
      }
      final point = LatLng(fix.latitude, fix.longitude);
      _select(NavigationPlace(label, point), destination: false);
      if (_mapReady) _map.move(point, 17);
    } on Exception {
      if (mounted) setState(() => _hint = failure);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _onTyped({required bool start}) {
    // Typing must stay cheap: rebuild only when something visible changes.
    final stale = (start ? _start : _end) != null || _hint != null;
    if (start) {
      _start = null;
    } else {
      _end = null;
    }
    _hint = null;
    _debounce?.cancel();
    final text = (start ? _from : _query).text.trim();
    if (text.length < 2) {
      if (stale || _results.isNotEmpty) {
        setState(() => _results = const []);
      }
      return;
    }
    if (stale) setState(() {});
    _debounce = Timer(
      const Duration(milliseconds: 450),
      () => _suggest(text, forStart: start),
    );
  }

  /// Search for whichever box is active (used by the keyboard search key).
  Future<void> _search() {
    _debounce?.cancel();
    final forStart = _fromFocus.hasFocus;
    return _suggest(
      (forStart ? _from : _query).text.trim(),
      forStart: forStart,
    );
  }

  Future<void> _suggest(String query, {required bool forStart}) async {
    if (query.isEmpty) return;
    final failure = l10n.navFailure;
    final noResults = l10n.navNoPlaces;
    setState(() => _searching = true);
    try {
      final matches = await service.findPlaces(
        query,
        _start?.point ?? bandraPilot,
      );
      if (!mounted || (forStart ? _from : _query).text.trim() != query) return;
      setState(() {
        _results = matches;
        _resultsForStart = forStart;
        _hint = matches.isEmpty ? noResults : null;
      });
    } on Exception {
      if (mounted) setState(() => _hint = failure);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  /// A typed place the user never tapped from the list: use the best match.
  Future<NavigationPlace?> _resolveTyped(
    TextEditingController box,
    LatLng origin,
  ) async {
    final text = box.text.trim();
    if (text.isEmpty) return null;
    final matches = await service.findPlaces(text, origin);
    if (matches.isEmpty) return null;
    box.text = matches.first.name;
    return matches.first;
  }

  Future<void> _plan() async {
    if (_loading) return;
    FocusScope.of(context).unfocus();
    _debounce?.cancel();
    final strings = l10n;
    setState(() {
      _loading = true;
      _message = null;
      _results = const [];
    });
    NavigationPlace? start, end;
    try {
      start = _start ??= await _resolveTyped(_from, bandraPilot);
      end = _end ??= await _resolveTyped(_query, start?.point ?? bandraPilot);
    } on Exception {
      if (mounted) {
        setState(() {
          _message = strings.navFailure;
          _loading = false;
        });
      }
      return;
    }
    if (!mounted) return;
    if (start == null || end == null) {
      setState(() {
        _loading = false;
        _message = _from.text.trim().isEmpty || _query.text.trim().isEmpty
            ? strings.navSelectPoints
            : strings.navNoPlaces;
      });
      return;
    }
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
    if (_transit) {
      try {
        final journeys = await service.requestJourneys(request);
        if (!mounted) return;
        unawaited(
          Navigator.pushNamed(
            context,
            '/transit-journeys',
            arguments: TransitPlan(journeys, start, end),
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
      return;
    }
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

  /// The same map instance is reused while the markers are unchanged, so typing
  /// in the boxes does not rebuild the (expensive) map on every keystroke.
  Widget _mapWidget() {
    final key = (_start?.point, _end?.point);
    if (_mapCache == null || _mapKey != key) {
      _mapKey = key;
      _mapCache = OsmRouteMap(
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
      );
    }
    return RepaintBoundary(child: _mapCache);
  }

  /// A new message scrolls into view; otherwise it can sit behind the pinned button and the
  /// user sees nothing happen.
  void _revealMessage() {
    if (_message == _shownMessage) return;
    _shownMessage = _message;
    if (_message == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final context = _bannerKey.currentContext;
      if (mounted && context != null) {
        unawaited(
          Scrollable.ensureVisible(
            context,
            duration: const Duration(milliseconds: 250),
            alignment: 0.2,
          ),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    _revealMessage();
    return _layout();
  }

  Widget _layout() => DirectionsLayout(
    title: l10n.navDirectionsTitle,
    bottom: const MainTabs(selected: 1),
    map: _mapWidget(),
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
      if (_message != null)
        Semantics(
          liveRegion: true,
          child: Container(
            key: _bannerKey,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFDECEA),
              border: Border.all(color: const Color(0xFFB3261E), width: 2),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                const Icon(Icons.error_outline, color: Color(0xFFB3261E)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _message!,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      // A fixed-height slot, so showing the bar never shifts the boxes below it
      // (a shift rebuilds them, drops focus and closes the keyboard).
      SizedBox(
        height: 4,
        child: _loading || _searching ? const LinearProgressIndicator() : null,
      ),
      DirectionCard(
        key: const ValueKey('from-to-card'),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 16),
              child: Column(
                children: [
                  Icon(Icons.trip_origin, size: 20, color: Color(0xFF1A73E8)),
                  SizedBox(height: 4),
                  Icon(Icons.more_vert, size: 16),
                  SizedBox(height: 4),
                  Icon(Icons.place, size: 24, color: Color(0xFFD93025)),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                children: [
                  TextField(
                    controller: _from,
                    focusNode: _fromFocus,
                    textInputAction: TextInputAction.next,
                    onChanged: (_) => _onTyped(start: true),
                    onSubmitted: (_) => _search(),
                    decoration: InputDecoration(
                      labelText: l10n.navFromHint,
                      suffixIcon: IconButton(
                        tooltip: l10n.navGps,
                        onPressed: _loading ? null : _gps,
                        icon: const Icon(Icons.my_location),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _query,
                    focusNode: _toFocus,
                    textInputAction: TextInputAction.search,
                    onChanged: (_) => _onTyped(start: false),
                    onSubmitted: (_) => _search(),
                    decoration: InputDecoration(
                      labelText: l10n.navToHint,
                      prefixIcon: IconButton(
                        tooltip: l10n.voiceDestination,
                        onPressed: _loading
                            ? null
                            : () async {
                                final changed = await showVoiceEntry(
                                  context,
                                  _query,
                                );
                                if (!mounted || !changed) return;
                                setState(() => _end = null);
                                _toFocus.requestFocus();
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
                ],
              ),
            ),
            IconButton(
              tooltip: l10n.navSwap,
              onPressed: _loading ? null : _swap,
              icon: const Icon(Icons.swap_vert),
            ),
          ],
        ),
      ),
      SegmentedButton<bool>(
        key: const Key('travel-mode'),
        segments: [
          ButtonSegment(
            value: false,
            icon: const Icon(Icons.directions_walk),
            label: Text(l10n.navModeWalk),
          ),
          ButtonSegment(
            value: true,
            icon: const Icon(Icons.directions_transit_outlined),
            label: Text(l10n.navModeTransit),
          ),
        ],
        selected: {_transit},
        onSelectionChanged: _loading
            ? null
            : (value) => setState(() => _transit = value.first),
      ),
      if (_fromFocus.hasFocus ||
          _toFocus.hasFocus ||
          _results.isNotEmpty ||
          _hint != null)
        DirectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_fromFocus.hasFocus)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    Icons.my_location,
                    color: Color(0xFF1A73E8),
                  ),
                  title: Text(l10n.navYourLocation),
                  onTap: _loading
                      ? null
                      : () async {
                          await _gps();
                          if (mounted && _start != null) {
                            _afterPick(wasStart: true);
                          }
                        },
                ),
              for (final place in _results)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.place_outlined),
                  title: Text(place.name),
                  subtitle: place.distanceM == null
                      ? null
                      : Text('${place.distanceM!.round()} m'),
                  onTap: () {
                    final wasStart = _resultsForStart;
                    _select(place, destination: !wasStart);
                    if (_mapReady) _map.move(place.point, 17);
                    _afterPick(wasStart: wasStart);
                  },
                ),
              if (_hint != null)
                Semantics(
                  liveRegion: true,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        const Icon(Icons.search_off),
                        const SizedBox(width: 10),
                        Expanded(child: Text(_hint!)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      TextButton.icon(
        onPressed: _loading ? null : _pilot,
        icon: const Icon(Icons.map_outlined),
        label: Text(l10n.navPilotRoute),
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
