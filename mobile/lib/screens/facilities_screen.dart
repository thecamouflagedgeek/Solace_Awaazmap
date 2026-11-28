import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../config/app_theme.dart';
import '../l10n/app_localizations.dart';
import '../models/voice_intent.dart';
import '../widgets/design.dart';

enum _Category {
  all(Icons.apps),
  hospital(Icons.local_hospital_outlined),
  pharmacy(Icons.medication_outlined),
  washroom(Icons.wc),
  rest(Icons.weekend_outlined),
  station(Icons.train_outlined),
  entrance(Icons.door_front_door_outlined);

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
  };
}

enum _Feature {
  ramp(Icons.accessible_forward),
  lift(Icons.elevator_outlined),
  wheelchair(Icons.accessible),
  stepFree(Icons.directions_walk),
  wideEntry(Icons.door_front_door_outlined);

  const _Feature(this.icon);
  final IconData icon;

  String label(AppLocalizations l) => switch (this) {
    ramp => l.facilityRamp,
    lift => l.facilityLift,
    wheelchair => l.medicalWheelchair,
    stepFree => l.stepFreeShort,
    wideEntry => l.facilityWideEntry,
  };
}

class _Sample {
  const _Sample(
    this.category,
    this.photo,
    this.km,
    this.minutes,
    this.features, {
    this.stepFree = true,
  });
  final _Category category;
  final Rect photo;
  final double km;
  final int minutes;
  final List<_Feature> features;
  final bool stepFree;

  String name(AppLocalizations l) => switch (category) {
    _Category.hospital => l.facilityHospital,
    _Category.pharmacy => l.facilityPharmacy,
    _ => l.facilityMetro,
  };

  String travel(AppLocalizations l) => l.facilityTravel(
    NumberFormat.decimalPattern(l.localeName).format(km),
    minutes,
  );
}

const _samples = [
  _Sample(_Category.hospital, Rect.fromLTRB(49, 865, 254, 1021), 1.2, 4, [
    _Feature.ramp,
    _Feature.lift,
    _Feature.wheelchair,
  ]),
  _Sample(_Category.pharmacy, Rect.fromLTRB(49, 1090, 254, 1252), 1.5, 5, [
    _Feature.stepFree,
    _Feature.wideEntry,
  ]),
  _Sample(_Category.station, Rect.fromLTRB(49, 1319, 254, 1480), 2.3, 8, [
    _Feature.lift,
    _Feature.ramp,
  ], stepFree: false),
];

class FacilitiesScreen extends StatefulWidget {
  const FacilitiesScreen({super.key});

  @override
  State<FacilitiesScreen> createState() => _FacilitiesScreenState();
}

class _FacilitiesScreenState extends State<FacilitiesScreen> {
  _Category category = _Category.all;
  bool stepFree = false;

  bool _readArguments = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_readArguments) return;
    _readArguments = true;
    final argument = ModalRoute.of(context)?.settings.arguments;
    if (argument is VoiceIntent) {
      category =
          _Category.values
              .where((value) => value.name == argument.facilityCategory)
              .firstOrNull ??
          _Category.all;
      stepFree =
          argument.requirements.contains('step_free') ||
          argument.requirements.contains('avoid_stairs');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final results = _samples
        .where(
          (item) =>
              (category == _Category.all || item.category == category) &&
              (!stepFree || item.stepFree),
        )
        .toList();
    return Scaffold(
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
                  onChanged: (value) => setState(() => stepFree = value),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 5),
                child: Text(
                  l.facilitySampleNotice,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              if (results.isEmpty)
                Surface(
                  child: Text(
                    stepFree
                        ? l.noStepFreeFacilityResults(category.label(l))
                        : l.noFacilityResults(category.label(l)),
                  ),
                ),
              for (final item in results)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _ResultCard(
                    item: item,
                    onTap: () => _showDetails(item, l),
                  ),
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
                onTap: () => setState(
                  () => category = category == choice ? _Category.all : choice,
                ),
              ),
            ),
          SizedBox(
            width: width,
            child: _CategoryTile(
              icon: Icons.more_horiz,
              label: l.facilityMore,
              selected: category == _Category.entrance,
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
            for (final option in [_Category.all, _Category.entrance])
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
    if (mounted && selected != null) setState(() => category = selected);
  }

  void _showDetails(_Sample item, AppLocalizations l) {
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
                item.name(l),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 7),
              Text(l.facilitySampleDetail),
              const SizedBox(height: 9),
              _AccessBadge(stepFree: item.stepFree),
              const SizedBox(height: 9),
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
  final _Sample item;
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
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 85,
                  height: 74,
                  child: _FacilityPhoto(item.photo),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final title = Text(
                          item.name(l),
                          style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 14,
                            height: 1.12,
                          ),
                        );
                        final badge = _AccessBadge(stepFree: item.stepFree);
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
                            badge,
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 3),
                    Text(
                      item.travel(l),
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
  const _AccessBadge({required this.stepFree});
  final bool stepFree;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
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
            Text(
              stepFree ? l.facilityAccessible : l.facilityPartial,
              style: TextStyle(
                color: color,
                fontSize: 10,
                fontWeight: FontWeight.w800,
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
  final List<_Feature> features;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final feature in features)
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
                  Icon(feature.icon, size: 12),
                  const SizedBox(width: 3),
                  Text(
                    feature.label(l),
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
