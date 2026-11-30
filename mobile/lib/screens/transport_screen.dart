import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_theme.dart';
import '../config/api_config.dart';
import '../l10n/app_localizations.dart';
import '../models/route_model.dart';
import '../models/station_access.dart';
import '../models/transit_model.dart';
import '../models/voice_intent.dart';
import '../providers/app_provider.dart';
import '../providers/auth_provider.dart';
import '../services/api_service.dart';
import '../services/location_service.dart';
import '../services/station_service.dart';
import '../widgets/design.dart';
import '../widgets/awaaz_voice_fab.dart';
import '../widgets/osm_route_map.dart';
import '../widgets/sos_button.dart';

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
  String? _mode = 'metro';
  String? _target;
  LatLng? _origin;
  final _accessKey = GlobalKey();
  bool _loading = true, _initialized = false, _usingFallbackArea = false;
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
    _usingFallbackArea = here == null && target == null;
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
      _access = null;
      _selected = null;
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
      await _select(stops.first.stopId);
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = _serviceError(error, failure);
        });
      }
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
      _access = null;
    });
    try {
      final access = await _service.access(stopId, from: _origin);
      if (!mounted || _selected != stopId) return;
      setState(() {
        _access = access;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = _serviceError(error, failure);
        });
      }
    } on Exception {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = failure;
        });
      }
    }
  }

  String _serviceError(ApiException error, String fallback) =>
      error.code == 'connection_timeout' ||
          error.code == 'connection_error' ||
          error.statusCode == null
      ? 'Cannot reach the AwaazMap service at ${ApiConfig.baseUrl}. Start the backend and connect this device to the same Wi-Fi.'
      : fallback;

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
      _usingFallbackArea = false;
      await _loadStops(_origin!);
    } on Exception {
      if (mounted) setState(() => _error = failure);
    }
  }

  void _plan([TransitDraft? draft]) {
    final origin = _origin;
    Navigator.pushNamed(
      context,
      '/destination',
      arguments:
          draft ??
          TransitDraft(
            origin: origin == null
                ? null
                : NavigationPlace(l.navYourLocation, origin),
          ),
    );
  }

  void _changeMode(String? mode) {
    if (_loading || _mode == mode) return;
    _mode = mode;
    _selected = null;
    _access = null;
    unawaited(_loadStops(_origin ?? bandraPilot));
  }

  Future<void> _nearby() async {
    final chosen = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              leading: const Icon(Icons.my_location),
              title: Text(l.navGps),
              onTap: () => Navigator.pop(sheet, ''),
            ),
            for (final stop in _stops)
              ListTile(
                leading: Icon(_modeIcon(stop.mode)),
                title: Text(stop.name),
                subtitle: Text(_modeName(stop.mode)),
                trailing: Text(_distance(stop.distanceM)),
                onTap: () => Navigator.pop(sheet, stop.stopId),
              ),
            if (_stops.isEmpty) ListTile(title: Text(l.transportNoStops)),
          ],
        ),
      ),
    );
    if (!mounted || chosen == null) return;
    if (chosen.isEmpty) {
      await _useMyLocation();
    } else {
      await _select(chosen);
    }
  }

  Future<void> _handleVoiceCommand(VoiceIntent command, String transcript) async {
    final query = '${command.destination ?? ''} $transcript'.toLowerCase();
    final requestedMode = query.contains('metro') || query.contains('मेट्रो')
        ? 'metro'
        : query.contains('local train') || query.contains('railway') ||
                query.contains('लोकल') || query.contains('रेलवे')
            ? 'train'
            : query.contains('bus') || query.contains('बस')
                ? 'bus'
                : null;
    if (requestedMode != null && requestedMode != _mode) {
      _mode = requestedMode;
      await _loadStops(_origin ?? bandraPilot);
    } else if (_stops.isEmpty && !_loading) {
      await _loadStops(_origin ?? bandraPilot);
    }
    if (!mounted) return;
    if (_error != null) {
      await speakPageResponse(context, 'I could not load live station and boarding information. ${_error!}');
      return;
    }

    final namedStop = _stops.where((stop) {
      final name = stop.name.toLowerCase();
      return name.length >= 3 && query.contains(name);
    }).toList();
    TransportStopInfo? stop;
    if (namedStop.length == 1) {
      stop = namedStop.single;
    } else if (namedStop.length > 1) {
      await speakPageResponse(context, 'I found more than one matching station. Please say the station name more specifically.');
      return;
    } else if (query.contains('nearest') || query.contains('closest') ||
        query.contains('near me') || query.contains('सबसे पास')) {
      if (_stops.isNotEmpty) stop = _stops.first;
    } else if (_access != null) {
      stop = _access!.stop;
    }
    if (stop == null) {
      final options = _stops.take(4).map((item) => item.name).join(', ');
      await speakPageResponse(context, options.isEmpty
          ? 'No nearby stations were returned by the live transit service.'
          : 'Please name a station. Nearby options from the live service are $options.');
      return;
    }

    if (_selected != stop.stopId || _access == null) {
      await _select(stop.stopId);
    }
    if (!mounted) return;
    final access = _access;
    if (access == null) {
      await speakPageResponse(context, _error ?? 'Accessibility details are not available for ${stop.name}.');
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _accessKey.currentContext;
      if (target != null) Scrollable.ensureVisible(target, duration: const Duration(milliseconds: 350));
    });
    final featureQuery = command.accessibilityFeature?.toLowerCase() ?? '';
    final feature = access.features.where((item) {
      final text = '${item.type} ${item.name ?? ''}'.toLowerCase();
      if (featureQuery.isNotEmpty) return text.contains(featureQuery);
      if (query.contains('lift') || query.contains('elevator') || query.contains('लिफ्ट')) return text.contains('lift') || text.contains('elevator');
      if (query.contains('ramp') || query.contains('रैंप')) return text.contains('ramp');
      if (query.contains('boarding') || query.contains('platform')) return text.contains('boarding') || text.contains('platform');
      return true;
    }).toList();
    String featureStatus(StationFeature item) =>
        '${item.name ?? item.type}: ${item.status}${item.verified ? ', verified' : ', not verified'}';
    final accessLabel = access.level == 'yes' || access.level == 'step_free'
        ? 'step-free access is recorded'
        : access.level == 'no'
            ? 'step-free access is not recorded'
            : 'step-free access is not verified';
    final featureText = feature.isEmpty
        ? 'No matching lift, ramp or boarding feature was returned for this station.'
        : feature.map(featureStatus).join('. ');
    final distance = stop.distanceM == null ? '' : ', ${stop.distanceM!.round()} metres away';
    await speakPageResponse(context, '${stop.name}$distance. $accessLabel. $featureText');
  }

  void _timings() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            title: Text(l.transitTimings),
            subtitle: Text(l.transitTimingNote),
          ),
          for (final source in const [
            (
              'Mumbai Metro One',
              'https://www.reliancemumbaimetro.com/metro-train-schedule',
            ),
            (
              'Central Railway',
              'https://cr.indianrailways.gov.in/offerings/schemes-and-services/preview/1122',
            ),
            (
              'Mumbai One · MMRDA',
              'https://play.google.com/store/apps/details?id=com.mmrda',
            ),
          ])
            ListTile(
              title: Text(source.$1),
              trailing: const Icon(Icons.open_in_new),
              onTap: () async {
                try {
                  if (await launchUrl(
                    Uri.parse(source.$2),
                    mode: LaunchMode.externalApplication,
                  )) {
                    return;
                  }
                } catch (_) {}
                if (sheet.mounted) {
                  ScaffoldMessenger.of(
                    sheet,
                  ).showSnackBar(SnackBar(content: Text(l.accountUnavailable)));
                }
              },
            ),
        ],
      ),
    ),
  );

  Future<void> _saved() async {
    final id = context.read<AuthProvider>().user?.id;
    if (id == null) return;
    try {
      final raw = await context.read<AppProvider>().storage.readSavedTransit(
        id,
      );
      final entries = (jsonDecode(raw ?? '[]') as List)
          .cast<Map<String, dynamic>>();
      if (!mounted) return;
      final draft = await showModalBottomSheet<TransitDraft>(
        context: context,
        showDragHandle: true,
        builder: (sheet) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(title: Text(l.transitSavedRoutes)),
              if (entries.isEmpty)
                ListTile(title: Text(l.transitNoSavedRoutes)),
              for (final entry in entries)
                Builder(
                  builder: (context) {
                    final origin = NavigationPlace.fromJson(
                      entry['origin'] as Map<String, dynamic>,
                    );
                    final destination = NavigationPlace.fromJson(
                      entry['destination'] as Map<String, dynamic>,
                    );
                    return ListTile(
                      title: Text(origin.name),
                      subtitle: Text(destination.name),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.pop(
                        sheet,
                        TransitDraft(origin: origin, destination: destination),
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      );
      if (mounted && draft != null) _plan(draft);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l.accountUnavailable)));
      }
    }
  }

  String _distance(num? meters) => meters == null
      ? ''
      : meters >= 1000
      ? '${(meters / 1000).toStringAsFixed(1)} km'
      : '${meters.round()} m';

  Widget _photo(Rect region) => ReferencePhoto(
    region,
    asset: 'assets/images/transport-reference.png',
    sourceSize: const Size(823, 1600),
  );

  @override
  Widget build(BuildContext context) {
    final access = _access;
    final intent = ModalRoute.of(context)?.settings.arguments;
    return Scaffold(
      floatingActionButton: AwaazVoiceFab(onCommand: _handleVoiceCommand),
      appBar: AppBar(
        title: Row(
          children: [
            const IconTile(Icons.subway_outlined),
            const SizedBox(width: 10),
            Flexible(
              child: Text(l.publicTransport, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
        actions: const [
          HomeButton(),
          Padding(
            padding: EdgeInsetsDirectional.only(end: 12),
            child: SosButton(pill: true),
          ),
        ],
      ),
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: warmWash),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
              children: [
                _hero(),
                const SizedBox(height: 14),
                _modeTabs(),
                if (_usingFallbackArea) ...[
                  const SizedBox(height: 10),
                  Surface(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.location_searching, size: 18),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Location is unavailable. Showing the Bandra pilot area.',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                        TextButton(
                          onPressed: _loading ? null : _useMyLocation,
                          child: Text(l.navGps),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Surface(
                  color: const Color(0xffffedbd),
                  padding: EdgeInsets.zero,
                  child: ListTile(
                    leading: const IconTile(Icons.alt_route),
                    title: Text(
                      l.planTransit,
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 17,
                      ),
                    ),
                    subtitle: Text(l.transitPlanSubtitle),
                    trailing: Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: ink,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: const Icon(
                        Icons.chevron_right,
                        color: Colors.white,
                      ),
                    ),
                    onTap: _plan,
                  ),
                ),
                const SizedBox(height: 14),
                if (intent case VoiceIntent(accessibilityFeature: 'lift'))
                  Surface(child: Text(l.voiceLiftQuery)),
                if (_loading) const LinearProgressIndicator(),
                if (_error != null) _errorCard(_error!),
                Surface(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(l.transitBoardingTitle, style: _heading),
                      const SizedBox(height: 4),
                      Text(l.transitBoardingSubtitle),
                      if (access != null) _stationSummary(access),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _quickActions(),
                const SizedBox(height: 14),
                _stopPicker(),
                if (access != null) ...[
                  const SizedBox(height: 12),
                  KeyedSubtree(key: _accessKey, child: _featuresCard(access)),
                  if (access.route != null || access.hasRouteError) ...[
                    const SizedBox(height: 12),
                    _routeCard(access),
                  ],
                  const SizedBox(height: 12),
                  _avoidCard(access),
                  if (access.stop.mode == 'train') ...[
                    const SizedBox(height: 12),
                    _helpCard(access),
                  ],
                ],
                const SizedBox(height: 12),
                Text(l.transportDataNote, style: const TextStyle(fontSize: 13)),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: () => launchUrl(
                      Uri.https('www.openstreetmap.org', '/copyright'),
                      mode: LaunchMode.externalApplication,
                    ),
                    child: const Text('© OpenStreetMap contributors'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static const _heading = TextStyle(fontSize: 19, fontWeight: FontWeight.w900);

  Widget _hero() => ClipRRect(
    borderRadius: BorderRadius.circular(22),
    child: AspectRatio(
      aspectRatio: 2.85,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: ink),
          Positioned.fill(
            left: 62,
            child: _photo(const Rect.fromLTRB(290, 231, 795, 498)),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Color(0xff191917),
                  Color(0xff191917),
                  Color(0x99191917),
                  Colors.transparent,
                ],
                stops: [0, .16, .36, .68],
              ),
            ),
          ),
          Positioned(
            top: 14,
            bottom: 12,
            left: 20,
            right: 20,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l.transitHero,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 23,
                        fontWeight: FontWeight.w900,
                        height: 1.08,
                      ),
                    ),
                    const SizedBox(height: 9),
                    Container(
                      height: 3,
                      width: 60,
                      decoration: BoxDecoration(
                        color: gold,
                        borderRadius: BorderRadius.circular(9),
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

  Widget _modeTabs() => Row(
    children: [
      for (final mode in const ['metro', 'train', 'bus'])
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: FilledButton(
              key: Key('tab-$mode'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                foregroundColor: ink,
                backgroundColor: _mode == mode ? gold : paper,
              ),
              onPressed: _loading ? null : () => _changeMode(mode),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(_modeIcon(mode), size: 18),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      mode == 'train' ? l.transitLocalTrain : _modeName(mode),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
    ],
  );

  Widget _quickActions() => Surface(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l.transitQuickActions, style: _heading),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (icon, title, action)
                in <(IconData, String, VoidCallback?)>[
                  (Icons.alt_route, l.transitNearbyStations, _nearby),
                  (Icons.calendar_month_outlined, l.transitTimings, _timings),
                  (
                    Icons.accessible,
                    l.transitAccessInfo,
                    _access == null
                        ? null
                        : () {
                            final target = _accessKey.currentContext;
                            if (target != null) {
                              Scrollable.ensureVisible(
                                target,
                                duration: const Duration(milliseconds: 250),
                              );
                            }
                          },
                  ),
                  (Icons.star_border, l.transitSavedRoutes, _saved),
                ])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xfffffaf2),
                      foregroundColor: ink,
                      shadowColor: const Color(0x352f1900),
                      elevation: 2,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(15),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 1,
                        vertical: 8,
                      ),
                      minimumSize: const Size(0, 74),
                    ),
                    onPressed: action,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, size: 23),
                        const SizedBox(height: 4),
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 11, height: 1.15),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    ),
  );

  Widget _stationSummary(StationAccess access) {
    final (icon, status, color) = _level(access.level);
    final distance = _distance(
      access.stop.distanceM ??
          _stops
              .where((stop) => stop.stopId == access.stop.stopId)
              .firstOrNull
              ?.distanceM,
    );
    return Column(
      children: [
        const SizedBox(height: 12),
        Row(
          children: [
            SizedBox(
              width: 105,
              height: 64,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Tooltip(
                  message: l.transitIllustration,
                  child: _photo(const Rect.fromLTRB(59, 948, 325, 1080)),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: Text(access.stop.name, style: _heading)),
                      if (distance.isNotEmpty)
                        Container(
                          margin: const EdgeInsetsDirectional.only(start: 4),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xffffedbd),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            distance,
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                    ],
                  ),
                  Row(
                    children: [
                      Icon(icon, color: color, size: 17),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          status,
                          style: TextStyle(
                            color: color,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (kind, symbol, label) in [
              ('lift', Icons.elevator_outlined, l.transitLift),
              ('ramp', Icons.accessible_forward, l.transitRamp),
              ('platform', Icons.accessible, l.transitPlatform),
              (
                'accessible_entrance',
                Icons.door_front_door_outlined,
                l.transitEntrance,
              ),
            ])
              Expanded(child: _summaryFeature(access, kind, symbol, label)),
          ],
        ),
      ],
    );
  }

  Widget _summaryFeature(
    StationAccess access,
    String kind,
    IconData icon,
    String label,
  ) {
    final items = access.features.where(
      (item) => item.type == kind && !item.demo && item.distanceM <= 150,
    );
    final verified = items.any(
      (item) => item.status == 'available' && item.verified,
    );
    final reported = items.any((item) => item.status == 'available');
    return Tooltip(
      message: verified
          ? l.transportBadgeVerified
          : reported
          ? l.transportBadgeUnverified
          : l.transportStatusUnknown,
      child: Column(
        children: [
          Icon(icon, size: 21),
          const SizedBox(height: 4),
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11),
          ),
          Icon(
            verified
                ? Icons.check_circle
                : reported
                ? Icons.info_outline
                : Icons.help_outline,
            size: 15,
            color: verified ? const Color(0xff1e6b34) : const Color(0xff666666),
          ),
        ],
      ),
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
                onSelected: _loading ? null : (_) => _changeMode(mode),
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
