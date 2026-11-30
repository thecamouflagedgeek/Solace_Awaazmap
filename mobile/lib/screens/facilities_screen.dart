import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/facility_model.dart';
import '../models/route_model.dart';
import '../providers/app_provider.dart';
import '../providers/voice_provider.dart';
import '../services/api_service.dart';
import '../services/location_service.dart';
import '../utils/coordinate_utils.dart';

import '../config/app_theme.dart';
import '../l10n/app_localizations.dart';
import '../models/voice_intent.dart';
import '../widgets/design.dart';
import '../widgets/awaaz_voice_fab.dart';

enum _Category {
  all(Icons.apps),
  hospital(Icons.local_hospital_outlined),
  pharmacy(Icons.medication_outlined),
  washroom(Icons.wc),
  rest(Icons.weekend_outlined),
  station(Icons.train_outlined),
  entrance(Icons.door_front_door_outlined),
  lift(Icons.elevator_outlined);

  const _Category(this.icon);
  final IconData icon;

  String label(AppLocalizations l) => switch (this) {
    all => l.categoryAll,
    hospital => l.categoryHospitals,
    pharmacy => l.categoryPharmacies,
    washroom => l.categoryWashrooms,
    rest => l.categoryRest,
    station => l.categoryStations,
    entrance => l.categoryEntrances,
    lift => l.facilityLift,
  };
  String get wire => switch (this) {
    washroom => 'toilets',
    rest => 'resting_point',
    _ => name,
  };

  static _Category fromWire(String? value) => values.firstWhere(
    (item) => item.wire == value || item.name == value,
    orElse: () => all,
  );
}

String _name(Facility item, AppLocalizations l) =>
    item.name.isEmpty ? _Category.fromWire(item.category).label(l) : item.name;

class FacilitiesScreen extends StatefulWidget {
  const FacilitiesScreen({
    super.key,
    this.api,
    this.location = const LocationService(),
  });
  final ApiService? api;
  final LocationService location;

  @override
  State<FacilitiesScreen> createState() => _FacilitiesScreenState();
}

class _FacilitiesScreenState extends State<FacilitiesScreen> {
  _Category category = _Category.all;
  bool stepFree = false;

  ApiService? _ownedApi;
  GeoPoint? _origin;
  List<Facility> _results = const [];
  bool _readArguments = false,
      _loading = true,
      _failed = false,
      _gpsFailed = false;
  bool _findingLocation = false;
  int _lookup = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_readArguments) return;
    _readArguments = true;
    final argument = ModalRoute.of(context)?.settings.arguments;
    if (argument is VoiceIntent) {
      category = _Category.fromWire(argument.facilityCategory);
      stepFree =
          argument.requirements.contains('step_free') ||
          argument.requirements.contains('avoid_stairs') ||
          argument.requirements.contains('wheelchair_accessible');
    }
    unawaited(_load());
  }

  @override
  void dispose() {
    _ownedApi?.close();
    super.dispose();
  }

  Future<void> _load() async {
    final request = ++_lookup;
    setState(() {
      _loading = true;
      _failed = false;
      _results = const [];
    });
    final origin = _origin;
    final api =
        widget.api ??
        (_ownedApi ??= ApiService(receiveTimeout: const Duration(seconds: 18)));
    try {
      final response = await api.request<Map<String, dynamic>>(
        'GET',
        '/facilities/live-nearby',
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(seconds: 20),
        query: {
          if (origin != null) 'lat': origin.latitude,
          if (origin != null) 'lon': origin.longitude,
          if (category != _Category.all) 'category': category.wire,
          'step_free': stepFree,
        },
      );
      final results = (response['results'] as List<dynamic>)
          .map((row) => Facility.fromJson(row as Map<String, dynamic>))
          .toList();
      if (mounted && request == _lookup) setState(() => _results = results);
    } catch (_) {
      if (mounted && request == _lookup) setState(() => _failed = true);
    } finally {
      if (mounted && request == _lookup) setState(() => _loading = false);
    }
  }

  Future<void> _useLocation() async {
    setState(() {
      _findingLocation = true;
      _gpsFailed = false;
    });
    try {
      final fix = await widget.location.current();
      if (!mounted) return;
      if (fix == null || !fix.latitude.isFinite || !fix.longitude.isFinite) {
        setState(() => _gpsFailed = true);
        return;
      }
      setState(
        () => _origin = GeoPoint(
          latitude: fix.latitude,
          longitude: fix.longitude,
        ),
      );
      await _load();
    } on Exception {
      if (mounted) setState(() => _gpsFailed = true);
    } finally {
      if (mounted) setState(() => _findingLocation = false);
    }
  }

  void _setCategory(_Category choice) {
    setState(() => category = choice);
    unawaited(_load());
  }

  Future<void> _handleVoiceCommand(VoiceIntent command, String transcript) async {
    final query = '${command.facilityCategory ?? ''} $transcript'.toLowerCase();
    final requestedCategory = switch (true) {
      _ when query.contains('hospital') || query.contains('हॉस्पिटल') =>
        _Category.hospital,
      _ when query.contains('pharmacy') || query.contains('chemist') ||
          query.contains('दवा') || query.contains('फार्मेसी') => _Category.pharmacy,
      _ when query.contains('toilet') || query.contains('washroom') ||
          query.contains('restroom') || query.contains('शौचालय') =>
        _Category.washroom,
      _ when query.contains('rest') || query.contains('बैठने') => _Category.rest,
      _ when query.contains('station') || query.contains('स्टेशन') =>
        _Category.station,
      _ when query.contains('lift') || query.contains('elevator') => _Category.lift,
      _ when query.contains('entrance') || query.contains('प्रवेश') =>
        _Category.entrance,
      _ => _Category.fromWire(command.facilityCategory),
    };
    final accessibleOnly = command.intent == IntentType.findAccessibleFacility ||
        command.requirements.any((value) => const {
          'step_free', 'avoid_stairs', 'wheelchair_accessible'
        }.contains(value)) ||
        query.contains('accessible') || query.contains('wheelchair') ||
        query.contains('step free') || query.contains('दिव्यांग');
    if (mounted) {
      setState(() {
        category = requestedCategory;
        stepFree = accessibleOnly;
      });
    }
    await _load();
    if (!mounted) return;
    final voice = context.read<VoiceProvider>();
    final language = context.read<AppProvider>().locale.toLanguageTag();
    if (_failed) {
      await voice.speak('I could not reach the live nearby facilities service. Please try again.', language);
      return;
    }
    if (_results.isEmpty) {
      await voice.speak('No ${category.label(AppLocalizations.of(context)!)} were returned for the selected location${stepFree ? ' with the accessibility filter' : ''}.', language);
      return;
    }
    final summary = _results.take(3).map((item) {
      final distance = item.distanceM == null
          ? ''
          : item.distanceM! >= 1000
              ? ', ${(item.distanceM! / 1000).toStringAsFixed(1)} kilometres'
              : ', ${item.distanceM!.round()} metres';
      final access = item.accessibilityStatus == AccessibilityStatus.verifiedForProfile
          ? ' accessibility marked verified for your profile'
          : item.accessibilityStatus == AccessibilityStatus.inaccessible
              ? ' marked inaccessible'
              : ' accessibility not verified';
      return '${_name(item, AppLocalizations.of(context)!)}$distance,$access';
    }).join('. ');
    await voice.speak('Nearby ${category.label(AppLocalizations.of(context)!)}: $summary.', language);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return Scaffold(
      floatingActionButton: AwaazVoiceFab(onCommand: _handleVoiceCommand),
      backgroundColor: const Color(0xfffaf2e0),
      appBar: AppBar(
        backgroundColor: paper,
        centerTitle: false,
        toolbarHeight: 68,
        titleSpacing: 0,
        title: Row(
          children: [
            const IconTile(Icons.location_on_outlined, size: 36),
            const SizedBox(width: 8),
            Flexible(child: Text(l.nearbyFacilities, maxLines: 2)),
          ],
        ),
        actions: [
          const HomeButton(),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: ink,
                backgroundColor: const Color(0xffffeae5),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                minimumSize: const Size(48, 48),
              ),
              onPressed: () => Navigator.pushNamed(context, '/sos'),
              icon: const Icon(Icons.emergency_outlined, color: emergencyRed),
              label: Text(
                'SOS',
                semanticsLabel: l.sos,
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
            children: [
              _HeroBanner(title: l.facilityHero),
              const SizedBox(height: 12),
              _categories(l),
              const SizedBox(height: 14),
              Surface(
                padding: EdgeInsets.zero,
                child: SwitchListTile(
                  secondary: const Icon(Icons.accessible, size: 29),
                  title: Text(l.facilityStepOnly),
                  value: stepFree,
                  activeTrackColor: gold,
                  activeThumbColor: Colors.white,
                  onChanged: (value) {
                    setState(() => stepFree = value);
                    unawaited(_load());
                  },
                ),
              ),
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    _origin == null
                        ? l.facilityConfiguredLocation
                        : l.facilityDeviceLocation,
                  ),
                  TextButton.icon(
                    onPressed: _findingLocation
                        ? null
                        : _origin == null
                        ? _useLocation
                        : () {
                            setState(() {
                              _origin = null;
                              _gpsFailed = false;
                            });
                            unawaited(_load());
                          },
                    icon: const Icon(Icons.my_location),
                    label: Text(
                      _origin == null ? l.navGps : l.facilityConfiguredLocation,
                    ),
                  ),
                ],
              ),
              if (_gpsFailed)
                Semantics(liveRegion: true, child: Text(l.navGpsUnavailable)),
              if (_loading || _findingLocation) const LinearProgressIndicator(),
              if (_failed)
                Surface(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        liveRegion: true,
                        child: Text(l.facilityLookupFailed),
                      ),
                      TextButton(
                        onPressed: _load,
                        child: Text(l.facilityRetry),
                      ),
                    ],
                  ),
                ),
              if (!_loading && !_failed && _results.isEmpty)
                Surface(
                  child: Text(
                    stepFree
                        ? l.noStepFreeFacilityResults(category.label(l))
                        : l.noFacilityResults(category.label(l)),
                  ),
                ),
              for (final item in _results)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _ResultCard(
                    item: item,
                    onTap: () => _showDetails(item, l),
                  ),
                ),
              TextButton(
                onPressed: () =>
                    launchUrl(Uri.https('www.openstreetmap.org', '/copyright')),
                child: const Text('© OpenStreetMap contributors'),
              ),
              const SizedBox(height: 12),
              _AssistantBanner(title: l.askAssistant, prompt: l.facilityPrompt),
            ],
          ),
        ),
      ),
    );
  }

  Widget _categories(AppLocalizations l) => LayoutBuilder(
    builder: (context, constraints) {
      const spacing = 7.0;
      final columns =
          constraints.maxWidth >= 336 &&
              MediaQuery.textScalerOf(context).scale(12) <= 16
          ? 6
          : 3;
      final width = (constraints.maxWidth - (columns - 1) * spacing) / columns;
      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
        children: [
          for (final choice in [
            _Category.hospital,
            _Category.pharmacy,
            _Category.washroom,
            _Category.rest,
            _Category.station,
          ])
            SizedBox(
              width: width,
              child: _CategoryTile(
                icon: choice.icon,
                label: choice.label(l),
                selected: category == choice,
                onTap: () =>
                    _setCategory(category == choice ? _Category.all : choice),
              ),
            ),
          SizedBox(
            width: width,
            child: _CategoryTile(
              icon: Icons.more_horiz,
              label: l.facilityMore,
              selected:
                  category == _Category.entrance || category == _Category.lift,
              onTap: () => _selectMore(l),
            ),
          ),
        ],
      );
    },
  );

  Future<void> _selectMore(AppLocalizations l) async {
    final selected = await showModalBottomSheet<_Category>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final option in [
              _Category.all,
              _Category.entrance,
              _Category.lift,
            ])
              ListTile(
                leading: Icon(option.icon),
                title: Text(option.label(l)),
                selected: category == option,
                onTap: () => Navigator.pop(context, option),
              ),
          ],
        ),
      ),
    );
    if (mounted && selected != null) _setCategory(selected);
  }

  void _showDetails(Facility item, AppLocalizations l) {
    final osm = Uri.tryParse(item.osmUrl ?? '');
    final canOpen =
        osm?.scheme == 'https' && osm?.host == 'www.openstreetmap.org';
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _name(item, l),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 7),
              Text(l.facilityMappedDetail),
              const SizedBox(height: 9),
              _AccessBadge(status: item.accessibilityDetail),
              const SizedBox(height: 9),
              if (canOpen)
                TextButton.icon(
                  onPressed: () =>
                      launchUrl(osm!, mode: LaunchMode.externalApplication),
                  icon: const Icon(Icons.open_in_new),
                  label: Text(l.facilityOpenMap),
                ),
              _Features(features: item.features),
            ],
          ),
        ),
      ),
    );
  }
}

class _FacilityPhoto extends StatelessWidget {
  const _FacilityPhoto(this.region);
  final Rect region;

  @override
  Widget build(BuildContext context) => ReferencePhoto(
    region,
    asset: 'assets/images/facilities-reference.png',
    sourceSize: const Size(900, 1748),
  );
}

class _HeroBanner extends StatelessWidget {
  const _HeroBanner({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(19),
    child: ColoredBox(
      color: const Color(0xff1d1e18),
      child: Stack(
        children: [
          const Positioned.fill(
            child: FractionallySizedBox(
              alignment: Alignment.centerRight,
              widthFactor: .67,
              child: _FacilityPhoto(Rect.fromLTRB(493, 220, 871, 509)),
            ),
          ),
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Color(0xff1d1e18),
                    Color(0xf21d1e18),
                    Color(0x001d1e18),
                  ],
                  stops: [0, .34, .82],
                ),
              ),
            ),
          ),
          FractionallySizedBox(
            widthFactor: .66,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 0, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 23,
                        height: 1.09,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: 58,
                    height: 4,
                    decoration: BoxDecoration(
                      color: gold,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  Widget _label() => Text(
    label,
    textAlign: TextAlign.center,
    style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800),
  );

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    child: Surface(
      color: selected ? honey : paper,
      padding: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 22),
                const SizedBox(height: 4),
                MediaQuery.textScalerOf(context).scale(12) <= 16
                    ? FittedBox(fit: BoxFit.scaleDown, child: _label())
                    : _label(),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.item, required this.onTap});
  final Facility item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return Surface(
      padding: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 10),
          child: Row(
            children: [
              IconTile(_Category.fromWire(item.category).icon, size: 49),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final title = Text(
                          _name(item, l),
                          style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 14,
                            height: 1.12,
                          ),
                        );
                        final badge = _AccessBadge(
                          status: item.accessibilityDetail,
                        );
                        if (constraints.maxWidth < 188 ||
                            MediaQuery.textScalerOf(context).scale(12) > 14) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [title, const SizedBox(height: 4), badge],
                          );
                        }
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: title),
                            const SizedBox(width: 4),
                            Flexible(child: badge),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 3),
                    if (item.distanceM case final num distance)
                      Text(
                        l.facilityMappedDistance(
                          NumberFormat.decimalPattern(l.localeName)
                              .format(distance),
                        ),
                        style: const TextStyle(color: Color(0xff57544e)),
                      ),
                    const SizedBox(height: 5),
                    _Features(features: item.features),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, size: 19),
            ],
          ),
        ),
      ),
    );
  }
}

class _AccessBadge extends StatelessWidget {
  const _AccessBadge({required this.status});
  final String? status;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final stepFree = status == 'yes' || status == 'designated';
    final color = stepFree ? const Color(0xff195b25) : ink;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: stepFree ? const Color(0xffe2f4ce) : const Color(0xffffedb6),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              stepFree ? Icons.check : Icons.schedule,
              size: 13,
              color: color,
            ),
            const SizedBox(width: 3),
            Flexible(
              child: Text(
                switch (status) {
                  'yes' || 'designated' => l.facilityAccessible,
                  'limited' => l.facilityPartial,
                  'no' => l.requirementsUnmet,
                  _ => l.accessUnknown,
                },
                softWrap: true,
                style: TextStyle(
                  color: color,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Features extends StatelessWidget {
  const _Features({required this.features});
  final List<String> features;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final feature in features.where(
          (value) => value == 'ramp' || value == 'lift',
        ))
          DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xfff0ece4),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    feature == 'ramp'
                        ? Icons.accessible_forward
                        : Icons.elevator_outlined,
                    size: 12,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    feature == 'ramp' ? l.facilityRamp : l.facilityLift,
                    style: const TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _AssistantBanner extends StatelessWidget {
  const _AssistantBanner({required this.title, required this.prompt});
  final String title;
  final String prompt;

  @override
  Widget build(BuildContext context) => Material(
    color: ink,
    borderRadius: BorderRadius.circular(18),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () => Navigator.pushNamed(context, '/assistant'),
      child: Stack(
        children: [
          Positioned(
            right: -20,
            bottom: -47,
            child: Transform.rotate(
              angle: -.17,
              child: Container(
                width: 130,
                height: 55,
                decoration: BoxDecoration(
                  color: gold,
                  borderRadius: BorderRadius.circular(28),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
            child: Row(
              children: [
                const IconTile(Icons.record_voice_over_outlined, size: 37),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        prompt,
                        style: const TextStyle(color: Color(0xffd7d3cd)),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: Colors.white),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
