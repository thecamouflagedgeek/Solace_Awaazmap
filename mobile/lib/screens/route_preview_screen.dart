import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:provider/provider.dart';

import '../config/app_theme.dart';
import '../l10n/app_localizations.dart';
import '../models/route_model.dart';
import '../providers/journey_provider.dart';
import '../providers/voice_provider.dart';
import '../models/voice_intent.dart';
import '../widgets/design.dart';
import '../widgets/navigation_map_shell.dart';
import '../widgets/navigation_maneuver.dart';
import '../utils/coordinate_utils.dart';
import 'journey_sharing_screen.dart';

class RoutePreviewScreen extends StatefulWidget {
  const RoutePreviewScreen({super.key});

  @override
  State<RoutePreviewScreen> createState() => _RoutePreviewScreenState();
}

class _RoutePreviewScreenState extends State<RoutePreviewScreen> {
  final _map = MapController();
  bool _compare = false;
  bool _voiceSummarySent = false;

  Future<void> _handleVoiceCommand(
    PlannedRoute plan,
    VoiceIntent command,
    String transcript,
  ) async {
    switch (command.intent) {
      case IntentType.startNavigation:
        await Navigator.pushNamed(context, '/navigation', arguments: plan);
      case IntentType.stopNavigation:
        Navigator.maybePop(context);
      case IntentType.shareJourney:
        await configureJourneySharing(
          context,
          plan.request.destination,
          plan.destination.name,
          originName: 'Route origin',
          routeGeometry: plan.route.geometry
              .map(
                (point) => GeoPoint(
                  latitude: point.latitude,
                  longitude: point.longitude,
                ),
              )
              .toList(),
          remainingM: plan.route.distanceM.toDouble(),
          etaMinutes: plan.route.estimatedDurationMin.ceil(),
        );
      default:
        await context.read<VoiceProvider>().speak(
          AppLocalizations.of(context)!.voiceClarifyCommand,
          Localizations.localeOf(context).toLanguageTag(),
        );
    }
  }

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final plan = ModalRoute.of(context)?.settings.arguments;
    if (plan is! PlannedRoute || plan.route.geometry.isEmpty) {
      return MissingRoute(title: l.routePreview);
    }
    final route = plan.route;
    if (plan.voiceInitiated && !_voiceSummarySent) {
      _voiceSummarySent = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final note = route.accessibilityDetail?.trim();
        final stairs = route.stairsPresent == true
            ? ' The route data reports stairs.'
            : '';
        final known = note == null || note.isEmpty
            ? ' Accessibility details may be incomplete; check the route details.'
            : ' Route note: $note';
        final locale = Localizations.localeOf(context).languageCode;
        final summary = switch (locale) {
          'hi' =>
            '${plan.destination.name} तक का मार्ग। ${route.distanceM.round()} मीटर, लगभग ${route.estimatedDurationMin.ceil()} मिनट।${route.stairsPresent == true ? ' मार्ग डेटा में सीढ़ियाँ दर्ज हैं।' : ''}${note == null || note.isEmpty ? ' सुलभता की जानकारी अधूरी हो सकती है।' : ' मार्ग नोट: $note'} शुरू करने के लिए हाँ कहें, या रद्द कहें।',
          'mr' =>
            '${plan.destination.name} पर्यंतचा मार्ग. ${route.distanceM.round()} मीटर, अंदाजे ${route.estimatedDurationMin.ceil()} मिनिटे.${route.stairsPresent == true ? ' मार्ग डेटामध्ये पायऱ्या नोंदवल्या आहेत.' : ''}${note == null || note.isEmpty ? ' प्रवेशयोग्यतेची माहिती अपूर्ण असू शकते.' : ' मार्गाची नोंद: $note'} सुरू करण्यासाठी हो म्हणा किंवा रद्द म्हणा.',
          _ =>
            'Route to ${plan.destination.name}. ${route.distanceM.round()} metres, about ${route.estimatedDurationMin.ceil()} minutes.$stairs$known Say yes to begin navigation, or say cancel.',
        };
        context.read<VoiceProvider>().speak(
          summary,
          Localizations.localeOf(context).toLanguageTag(),
        );
      });
    }
    return NavigationMapShell(
      remainingDistanceM: route.distanceM,
      plan: plan,
      controller: _map,
      onVoiceCommand: (command, transcript) =>
          _handleVoiceCommand(plan, command, transcript),
      compare: _compare,
      banner: Align(
        alignment: Alignment.centerLeft,
        child: _RouteDestination(
          title: plan.destination.name,
          subtitle: l.navOverview,
        ),
      ),
      summary: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: NavigationMetric(
                  Icons.schedule,
                  l.arrivalEstimate,
                  '${route.estimatedDurationMin} min',
                ),
              ),
              Expanded(
                child: NavigationMetric(
                  Icons.alt_route,
                  l.navPrimary,
                  '${route.distanceM} m',
                ),
              ),
            ],
          ),
          SwitchListTile(
            title: const Text('Share my journey'),
            value: context.watch<JourneyProvider>().matches(
              plan.request.destination,
            ),
            onChanged: (on) async {
              if (on) {
                await configureJourneySharing(
                  context,
                  plan.request.destination,
                  plan.destination.name,
                  originName: 'Your location',
                  routeGeometry: route.geometry
                      .map(
                        (point) => GeoPoint(
                          latitude: point.latitude,
                          longitude: point.longitude,
                        ),
                      )
                      .toList(),
                  remainingM: route.distanceM.toDouble(),
                  etaMinutes: route.estimatedDurationMin.ceil(),
                );
              } else {
                await endJourneySharing(context);
              }
            },
          ),
        ],
      ),
      primaryAction: FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: gold,
          foregroundColor: ink,
        ),
        onPressed: () =>
            Navigator.pushNamed(context, '/navigation', arguments: plan),
        icon: const Icon(Icons.navigation_outlined),
        label: Text(l.navStart),
      ),
      details: [
        if (route.shortest.length > 1)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(l.navCompare),
            value: _compare,
            subtitle: _compare
                ? Text(
                    l.navShortest +
                        (route.shortestDistanceM == null
                            ? ''
                            : ' · ${route.shortestDistanceM} m') +
                        (route.shortestHasStairs == true
                            ? ' · ${l.navStairs}'
                            : ''),
                  )
                : null,
            onChanged: (value) => setState(() => _compare = value),
          ),
        RouteAccessDetails(route: route),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text(l.navSteps),
          children: [
            if (route.instructions.isEmpty) ListTile(title: Text(l.navNoSteps)),
            for (final instruction in route.instructions)
              ListTile(
                leading: Icon(instruction.icon, color: ink),
                title: Text(instruction.display(l)),
              ),
          ],
        ),
      ],
    );
  }
}

class _RouteDestination extends StatelessWidget {
  const _RouteDestination({required this.title, required this.subtitle});
  final String title, subtitle;

  @override
  Widget build(BuildContext context) => Material(
    elevation: 4,
    color: ink,
    borderRadius: BorderRadius.circular(18),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            subtitle,
            style: const TextStyle(fontWeight: FontWeight.w700, color: gold),
          ),
          Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: Colors.white,
            ),
          ),
        ],
      ),
    ),
  );
}

class MissingRoute extends StatelessWidget {
  const MissingRoute({super.key, required this.title});
  final String title;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return DesignPage(
      title: title,
      children: [
        Text(l.navSelectPoints),
        FilledButton(
          onPressed: () =>
              Navigator.pushReplacementNamed(context, '/destination'),
          child: Text(l.planRoute),
        ),
      ],
    );
  }
}

class NavigationMetric extends StatelessWidget {
  const NavigationMetric(
    this.icon,
    this.label,
    this.value, {
    super.key,
    this.dark = false,
  });
  final IconData icon;
  final String label, value;
  final bool dark;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, color: dark ? const Color(0xffffd56b) : ink),
      const SizedBox(width: 8),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(color: dark ? Colors.white70 : ink)),
            Text(
              value,
              style: TextStyle(
                color: dark ? Colors.white : ink,
                fontWeight: FontWeight.w900,
                fontSize: 22,
              ),
            ),
          ],
        ),
      ),
    ],
  );
}
