import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../models/transit_model.dart';
import '../providers/app_provider.dart';
import '../providers/auth_provider.dart';
import '../widgets/design.dart';
import '../widgets/directions_layout.dart';
import '../widgets/osm_route_map.dart';
import 'route_preview_screen.dart' show MissingRoute;

const _good = Color(0xFF1E6B34),
    _warn = Color(0xFF8A5A00),
    _bad = Color(0xFFB3261E),
    _grey = Color(0xFF5F5F5F);

class TransitJourneysScreen extends StatefulWidget {
  const TransitJourneysScreen({super.key});

  @override
  State<TransitJourneysScreen> createState() => _TransitJourneysScreenState();
}

class _TransitJourneysScreenState extends State<TransitJourneysScreen> {
  int _selected = 0;
  bool _saving = false;
  AppLocalizations get l => AppLocalizations.of(context)!;

  Future<void> _save(TransitPlan plan) async {
    final account = context.read<AuthProvider>().user?.id;
    if (account == null || _saving) return;
    final store = context.read<AppProvider>().storage;
    setState(() => _saving = true);
    try {
      final raw = await store.readSavedTransit(account);
      final current = (jsonDecode(raw ?? '[]') as List).cast<Object>();
      final route = {
        'origin': plan.origin.toJson(),
        'destination': plan.destination.toJson(),
      };
      final encoded = jsonEncode(route);
      await store.saveTransit(
        account,
        jsonEncode([
          route,
          ...current.where((item) => jsonEncode(item) != encoded).take(19),
        ]),
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l.transitRouteSaved)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l.accountUnavailable)));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _variant(TransitJourney j) => switch (j.id) {
    'fastest' => l.transitFastest,
    'no_train' => l.transitNoTrain,
    'no_bus' => l.transitNoBus,
    'fewest_changes' => l.transitFewest,
    _ => j.stepFreeRequested ? l.transitBestStepFree : l.transitBest,
  };

  String _mode(String? mode) => switch (mode) {
    'train' => l.modeTrain,
    'metro' => l.modeMetro,
    'monorail' => l.modeMonorail,
    'ferry' => l.modeFerry,
    _ => l.modeBus,
  };

  IconData _icon(String? mode) => switch (mode) {
    'train' => Icons.train_outlined,
    'metro' => Icons.subway_outlined,
    'monorail' => Icons.tram_outlined,
    'ferry' => Icons.directions_boat_outlined,
    _ => Icons.directions_bus_outlined,
  };

  (IconData, String, Color) _level(String level) => switch (level) {
    'reported' => (Icons.check_circle, l.transitLevelReported, _good),
    'limited' => (Icons.warning_amber_rounded, l.transitLevelLimited, _warn),
    'not_accessible' => (Icons.block, l.transitLevelNone, _bad),
    _ => (Icons.help_outline, l.transitLevelUnknown, _grey),
  };

  String _feature(String code) => switch (code) {
    'lift' => l.featLift,
    'entrance' => l.featEntrance,
    'toilets' => l.featToilet,
    'tactile_paving' => l.featTactile,
    'shelter' => l.featShelter,
    _ => l.featRest,
  };

  Widget _badge(IconData icon, String text, Color color) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 16, color: color),
      const SizedBox(width: 4),
      Flexible(
        child: Text(
          text,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ),
    ],
  );

  Widget _stationRow(String action, TransitStation s) {
    final (icon, text, color) = _level(s.level);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$action: ${s.name}',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          _badge(icon, text, color),
          if (s.features.isNotEmpty)
            Text(
              s.features.map(_feature).join(' · '),
              style: const TextStyle(fontSize: 13),
            ),
          if (s.stopId != null)
            TextButton(
              onPressed: () => Navigator.pushNamed(
                context,
                '/transport',
                arguments: TransportTarget(s.stopId!, s.point, s.mode),
              ),
              child: Text(l.transitStationDetails),
            ),
        ],
      ),
    );
  }

  Widget _walkLeg(TransitLeg leg) {
    final place = (leg.to ?? leg.from)?.name ?? '';
    final title = switch (leg.role) {
      'access' => l.transitWalkTo(leg.distanceM.toString(), place),
      'egress' => l.transitWalkFromStation(leg.distanceM.toString(), place),
      _ => l.transitChange(leg.distanceM.toString(), place),
    };
    return Surface(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.directions_walk),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                Text(l.transitMinutes(leg.minutes.toString())),
                if (leg.error != null)
                  _badge(Icons.info_outline, l.transitWalkEstimate, _warn)
                else if (leg.stairs == true)
                  _badge(Icons.stairs_outlined, l.transitStairsWalk, _bad)
                else
                  _badge(Icons.accessible, l.transitStepFreeWalk, _good),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _rideLeg(TransitLeg leg) {
    final name = [_mode(leg.mode), if (leg.line != null) leg.line!].join(' · ');
    return Surface(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(_icon(leg.mode)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: const TextStyle(fontWeight: FontWeight.w900)),
                if (leg.towards != null) Text(l.transitTowards(leg.towards!)),
                Text(
                  '${leg.from!.name} → ${leg.to!.name}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(l.transitStops(leg.stops, leg.minutes.toString())),
                if (leg.intermediate.isNotEmpty && leg.intermediate.length <= 6)
                  Text(
                    l.transitVia(leg.intermediate.join(', ')),
                    style: const TextStyle(fontSize: 13),
                  ),
                _stationRow(l.transitBoard, leg.from!),
                _stationRow(l.transitGetOff, leg.to!),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _issues(TransitJourney j) {
    if (j.issues.isEmpty && !j.relaxed) return const SizedBox.shrink();
    String text(TransitIssue i) => switch (i.code) {
      'not_accessible' => l.transitIssueNone(i.station),
      'limited' => l.transitIssueLimited(i.station),
      _ => l.transitIssueUnknown(i.station),
    };
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF4E5),
        border: Border.all(color: _warn, width: 2),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.warning_amber_rounded, color: _warn),
              const SizedBox(width: 8),
              Text(
                l.transitIssuesTitle,
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ],
          ),
          if (j.relaxed)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                l.transitRelaxed,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          for (final i in j.issues)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('• ${text(i)}'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final plan = ModalRoute.of(context)?.settings.arguments;
    if (plan is! TransitPlan || plan.journeys.isEmpty) {
      return MissingRoute(title: l.transitTitle);
    }
    final journey = plan.journeys[_selected.clamp(0, plan.journeys.length - 1)];
    final (levelIcon, levelText, levelColor) = _level(journey.level);
    return DirectionsLayout(
      title: l.transitTitle,
      bottom: const MainTabs(selected: 1),
      map: OsmRouteMap(
        key: ValueKey('${journey.id}-${journey.minutes}'),
        start: plan.origin.point,
        end: plan.destination.point,
        route: journey.geometry,
      ),
      children: [
        OutlinedButton.icon(
          onPressed: _saving ? null : () => _save(plan),
          icon: const Icon(Icons.star_border),
          label: Text(l.transitSaveRoute),
        ),
        Text(
          l.transitOptions,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (var i = 0; i < plan.journeys.length; i++)
              ChoiceChip(
                key: Key('journey-$i'),
                label: Text(
                  '${_variant(plan.journeys[i])} · ${l.transitMinutes(plan.journeys[i].minutes.toString())}',
                ),
                selected: i == _selected,
                onSelected: (_) => setState(() => _selected = i),
              ),
          ],
        ),
        DirectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${l.transitMinutes(journey.minutes.toString())} · ${l.transitChanges(journey.changes)} · ${l.transitWalkTotal(journey.walkM.toString())}',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 4),
              _badge(levelIcon, levelText, levelColor),
            ],
          ),
        ),
        _issues(journey),
        for (final leg in journey.legs)
          leg.isRide ? _rideLeg(leg) : _walkLeg(leg),
        Text(l.transitEstimate, style: const TextStyle(fontSize: 13)),
      ],
    );
  }
}
