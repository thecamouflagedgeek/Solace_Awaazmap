import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_localizations.dart';
import '../models/station_access.dart';
import '../models/transit_model.dart';
import '../models/voice_intent.dart';
import '../providers/app_provider.dart';
import '../services/api_service.dart';
import '../services/location_service.dart';
import '../services/station_service.dart';
import '../widgets/design.dart';
import '../widgets/osm_route_map.dart';

class TransportScreen extends StatefulWidget {
  const TransportScreen({super.key, this.api, this.location});
  final ApiService? api;
  final LocationService? location;

  @override
  State<TransportScreen> createState() => _TransportScreenState();
}

class _TransportScreenState extends State<TransportScreen> {
  List<TransportStopInfo> _stops = const [];
  StationAccess? _access;
  String? _selected, _error;
  String? _mode = 'train';
  String? _target;
  LatLng? _origin;
  bool _loading = true, _initialized = false;
  AppLocalizations get l => AppLocalizations.of(context)!;
  StationService get _service =>
      StationService(widget.api ?? context.read<AppProvider>().api);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final target = ModalRoute.of(context)?.settings.arguments;
    unawaited(_start(target is TransportTarget ? target : null));
  }

  /// Start from the device location when it is available (quietly: no error if it is not),
  /// otherwise from the middle of Mumbai. A station opened from a journey leg is shown as is.
  Future<void> _start(TransportTarget? target) async {
    LatLng? here;
    try {
      final fix = await (widget.location ?? const LocationService())
          .current()
          .timeout(const Duration(seconds: 4));
      if (fix != null && fix.accuracy.isFinite && fix.accuracy <= 200) {
        here = LatLng(fix.latitude, fix.longitude);
      }
    } on Exception {
      // permission denied, GPS off or too slow: fall back below
    }
    if (!mounted) return;
    _origin = here;
    if (target != null) {
      _mode = target.mode;
      _target = target.stopId;
      await _loadStops(target.point);
    } else {
      await _loadStops(here ?? bandraPilot);
    }
  }

  Future<void> _loadStops(LatLng center) async {
    final failure = l.transportLoadError;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final stops = await _service.nearbyStops(center, mode: _mode);
      if (!mounted) return;
      _stops = stops;
      if (stops.isEmpty) {
        setState(() {
          _access = null;
          _selected = null;
          _loading = false;
          _error = l.transportNoStops;
        });
        return;
      }
      if (_target != null) {
        final wanted = _target!;
        _target = null;
        await _select(wanted);
        return;
      }
      final first = stops.firstWhere(
        (stop) => stop.name.toLowerCase().contains('station'),
        orElse: () => stops.first,
      );
      await _select(first.stopId);
    } on Exception {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = failure;
        });
      }
    }
  }

  Future<void> _select(String stopId) async {
    final failure = l.transportLoadError;
    setState(() {
      _selected = stopId;
      _loading = true;
      _error = null;
    });
    try {
      final access = await _service.access(stopId, from: _origin);
      if (!mounted || _selected != stopId) return;
      setState(() {
        _access = access;
        _loading = false;
      });
    } on Exception {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = failure;
        });
      }
    }
  }

  Future<void> _useMyLocation() async {
    final failure = l.navGpsUnavailable;
    try {
      final fix = await (widget.location ?? const LocationService()).current();
      if (!mounted) return;
      if (fix == null) {
        setState(() => _error = failure);
        return;
      }
      _origin = LatLng(fix.latitude, fix.longitude);
      await _loadStops(_origin!);
    } on Exception {
      if (mounted) setState(() => _error = failure);
    }
  }

  @override
  Widget build(BuildContext context) {
    final access = _access;
    final intent = ModalRoute.of(context)?.settings.arguments;
    return DesignPage(
      title: l.publicTransport,
      children: [
        if (intent case VoiceIntent(accessibilityFeature: 'lift'))
          Surface(child: Text(l.voiceLiftQuery)),
        _stopPicker(),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null) _errorCard(_error!),
        if (access != null) ...[
          _statusCard(access),
          _featuresCard(access),
          if (access.route != null || access.hasRouteError) _routeCard(access),
          _avoidCard(access),
          _helpCard(access),
        ],
        Text(l.transportDataNote, style: const TextStyle(fontSize: 13)),
        FeatureLink(
          Icons.directions_transit_outlined,
          l.planTransit,
          '/destination',
        ),
      ],
    );
  }

  String _modeName(String? mode) => switch (mode) {
    'train' => l.modeTrain,
    'metro' => l.modeMetro,
    'monorail' => l.modeMonorail,
    'bus' => l.modeBus,
    'ferry' => l.modeFerry,
    _ => l.modeAll,
  };

  IconData _modeIcon(String? mode) => switch (mode) {
    'train' => Icons.train_outlined,
    'metro' => Icons.subway_outlined,
    'monorail' => Icons.tram_outlined,
    'bus' => Icons.directions_bus_outlined,
    'ferry' => Icons.directions_boat_outlined,
    _ => Icons.directions_transit_outlined,
  };

  Widget _stopPicker() => Surface(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: ExpansionTile(
      // a new key per station collapses the list after a choice
      key: ValueKey('picker-${_selected ?? 'none'}-${_access == null}'),
      initiallyExpanded: _access == null,
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 8),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      shape: const Border(),
      collapsedShape: const Border(),
      title: Text(
        l.transportChooseStop,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
      ),
      subtitle: _access == null ? null : Text(_access!.stop.name),
      children: [
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final mode in const [
              null,
              'train',
              'metro',
              'monorail',
              'bus',
              'ferry',
            ])
              FilterChip(
                showCheckmark: false,
                key: Key('mode-${mode ?? 'all'}'),
                avatar: Icon(_modeIcon(mode), size: 18),
                label: Text(_modeName(mode)),
                selected: _mode == mode,
                onSelected: _loading
                    ? null
                    : (_) {
                        _mode = mode;
                        _loadStops(_origin ?? bandraPilot);
                      },
              ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final stop in _stops)
              ChoiceChip(
                showCheckmark: false,
                avatar: Icon(_modeIcon(stop.mode), size: 18),
                label: Text(
                  stop.distanceM == null
                      ? stop.name
                      : '${stop.name} · ${stop.distanceM!.round()} m',
                ),
                selected: stop.stopId == _selected,
                onSelected: _loading ? null : (_) => _select(stop.stopId),
              ),
          ],
        ),
        TextButton.icon(
          onPressed: _loading ? null : _useMyLocation,
          icon: const Icon(Icons.my_location),
          label: Text(l.navGps),
        ),
      ],
    ),
  );

  Widget _errorCard(String message) => Container(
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
            message,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        TextButton(
          onPressed: _loading
              ? null
              : () => _selected == null
                    ? _loadStops(_origin ?? bandraPilot)
                    : _select(_selected!),
          child: Text(l.transportReload),
        ),
      ],
    ),
  );

  (IconData, String, Color) _level(String level) => switch (level) {
    'verified' => (
      Icons.check_circle,
      l.transportStatusVerified,
      const Color(0xFF1E6B34),
    ),
    'reported' => (
      Icons.info_outline,
      l.transportStatusReported,
      const Color(0xFF8A5A00),
    ),
    'demo' => (
      Icons.science_outlined,
      l.transportStatusDemo,
      const Color(0xFF8A5A00),
    ),
    'limited' => (
      Icons.warning_amber_rounded,
      l.transportStatusLimited,
      const Color(0xFF8A5A00),
    ),
    'not_accessible' => (
      Icons.block,
      l.transportStatusNone,
      const Color(0xFFB3261E),
    ),
    _ => (
      Icons.help_outline,
      l.transportStatusUnknown,
      const Color(0xFF5F5F5F),
    ),
  };

  Widget _statusCard(StationAccess access) {
    final (icon, text, color) = _level(access.level);
    return Surface(
      child: Semantics(
        liveRegion: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 32),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_modeName(access.stop.mode)} · ${access.stop.name}',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    text,
                    style: TextStyle(fontWeight: FontWeight.w800, color: color),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _direction(String code) => switch (code) {
    'ne' => l.dirNE,
    'e' => l.dirE,
    'se' => l.dirSE,
    's' => l.dirS,
    'sw' => l.dirSW,
    'w' => l.dirW,
    'nw' => l.dirNW,
    _ => l.dirN,
  };

  (IconData, String) _featureLabel(StationFeature f) {
    final label = switch (f.type) {
      'lift' => switch (f.status) {
        'available' => l.featLift,
        'out_of_order' => l.featLiftBroken,
        _ => l.featLiftUnknown,
      },
      'ramp' => f.steep ? l.featRampSteep : l.featRamp,
      'accessible_entrance' => l.featEntrance,
      'entrance' =>
        f.status == 'not_accessible' ? l.featEntranceNo : l.featEntranceUnknown,
      'accessible_toilet' => l.featToilet,
      'toilet' => l.featToiletUnknown,
      'resting_point' => l.featRest,
      'tactile_paving' => l.featTactile,
      'shelter' => l.featShelter,
      'information_display' => l.featInfoDisplay,
      'audio_announcements' => l.featAudio,
      'tactile_map' => l.featTactileMap,
      _ => l.featStairs,
    };
    final icon = switch (f.type) {
      'lift' => Icons.elevator_outlined,
      'ramp' || 'accessible_entrance' || 'entrance' => Icons.accessible,
      'accessible_toilet' || 'toilet' => Icons.wc,
      'resting_point' => Icons.event_seat_outlined,
      'shelter' => Icons.roofing_outlined,
      'information_display' => Icons.info_outline,
      'audio_announcements' => Icons.volume_up_outlined,
      'tactile_map' => Icons.map_outlined,
      'tactile_paving' => Icons.blind,
      _ => Icons.stairs_outlined,
    };
    return (
      icon,
      f.name == null || f.name!.isEmpty ? label : '$label · ${f.name}',
    );
  }

  Widget _badge(String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      border: Border.all(color: color, width: 1.5),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      text,
      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color),
    ),
  );

  Widget _featuresCard(StationAccess access) => Surface(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l.transportFeaturesTitle,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
        ),
        if (access.features.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(l.transportFeaturesNone),
          ),
        for (final f in access.features)
          Builder(
            builder: (context) {
              final (icon, label) = _featureLabel(f);
              return ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  icon,
                  color: f.type == 'stairs' ? const Color(0xFFB3261E) : null,
                ),
                title: Text(label),
                subtitle: Wrap(
                  spacing: 6,
                  runSpacing: 2,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      l.transportWhere(
                        f.distanceM.toString(),
                        _direction(f.direction),
                      ),
                    ),
                    if (f.demo)
                      _badge(l.transportBadgeDemo, const Color(0xFF8A5A00))
                    else if (f.verified)
                      _badge(l.transportBadgeVerified, const Color(0xFF1E6B34))
                    else
                      _badge(
                        l.transportBadgeUnverified,
                        const Color(0xFF5F5F5F),
                      ),
                  ],
                ),
              );
            },
          ),
      ],
    ),
  );

  Widget _routeCard(StationAccess access) {
    final route = access.route;
    return Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l.transportRouteTitle,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 6),
          if (route != null) ...[
            Text(
              l.transportWalk(
                route.distanceM.toString(),
                route.minutes.toString(),
              ),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            if (route.shortestHasStairs && route.shortestM != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  l.transportStairsWarning(route.shortestM.toString()),
                ),
              ),
            for (final step in route.steps.take(6))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('• $step'),
              ),
          ] else
            Text(switch (access.routeErrorCode) {
              'origin_outside_coverage' => l.navOriginOutside,
              'destination_outside_coverage' => l.navDestinationOutside,
              _ => l.navNoRoute,
            }),
        ],
      ),
    );
  }

  Widget _avoidCard(StationAccess access) {
    final stairs = access.features.any((f) => f.type == 'stairs');
    final needed = access.level != 'verified' && access.level != 'reported';
    if (!needed && !stairs && access.alternatives.isEmpty) {
      return const SizedBox.shrink();
    }
    return Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l.transportAvoidTitle,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 6),
          Text(l.transportAvoidAdvice),
          if (needed) ...[
            const SizedBox(height: 10),
            Text(
              l.transportAlternativesTitle,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            if (access.alternatives.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(l.transportNoAlternatives),
              ),
            for (final alt in access.alternatives)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.directions_transit_outlined),
                title: Text(alt.name),
                subtitle: Text(
                  alt.routeM == null
                      ? l.transportNoWalkRoute
                      : l.transportWalk(
                          alt.routeM.toString(),
                          (alt.routeMinutes ?? 1).toString(),
                        ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _helpCard(StationAccess access) => Surface(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l.transportHelpTitle,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 6),
        Text(l.transportHelpNote),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () =>
              launchUrl(Uri(scheme: 'tel', path: access.helpPhone)),
          icon: const Icon(Icons.call),
          label: Text(l.transportCall),
        ),
      ],
    ),
  );
}
