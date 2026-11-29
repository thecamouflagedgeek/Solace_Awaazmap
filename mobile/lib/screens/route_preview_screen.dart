import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import '../l10n/app_localizations.dart';
import '../models/route_model.dart';
import '../widgets/accessibility_badge.dart';
import '../widgets/design.dart';
import '../widgets/directions_layout.dart';
import '../widgets/navigation_instruction.dart';
import '../widgets/osm_route_map.dart';

class RoutePreviewScreen extends StatefulWidget {
  const RoutePreviewScreen({super.key});

  @override
  State<RoutePreviewScreen> createState() => _RoutePreviewScreenState();
}

class _RoutePreviewScreenState extends State<RoutePreviewScreen> {
  bool _compare = false;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final plan = ModalRoute.of(context)?.settings.arguments;
    if (plan is! PlannedRoute) return MissingRoute(title: l.routePreview);
    final route = plan.route;
    return DirectionsLayout(
      title: l.navDirectionsTitle,
      map: OsmRouteMap(
        key: ValueKey(_compare),
        start: route.geometry.first,
        end: route.geometry.last,
        route: route.geometry,
        alternate: _compare ? route.shortest : const [],
      ),
      action: Row(
        children: [
          Expanded(
            child: NavigationMetric(
              Icons.schedule,
              l.arrivalEstimate,
              '${route.estimatedDurationMin} min',
            ),
          ),
          const SizedBox(width: 12),
          DirectionAction(
            label: l.navStart,
            icon: Icons.navigation_outlined,
            onPressed: () =>
                Navigator.pushNamed(context, '/navigation', arguments: plan),
          ),
        ],
      ),
      children: [
        DirectionCard(
          color: honey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l.navOverview,
                style: const TextStyle(color: ink, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 3),
              Text(
                plan.destination.name,
                style: const TextStyle(
                  color: ink,
                  fontWeight: FontWeight.w900,
                  fontSize: 25,
                ),
              ),
              const SizedBox(height: 18),
              NavigationMetric(
                Icons.alt_route,
                l.navPrimary,
                '${route.distanceM} m',
              ),
            ],
          ),
        ),
        if (route.shortest.length > 1)
          DirectionCard(
            child: Column(
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(l.navCompare),
                  value: _compare,
                  onChanged: (value) => setState(() => _compare = value),
                ),
                if (_compare)
                  Wrap(
                    spacing: 16,
                    children: [
                      Text(
                        '●  ${l.navPrimary}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        [
                          '···  ${l.navShortest}',
                          if (route.shortestDistanceM != null)
                            '${route.shortestDistanceM} m',
                          if (route.shortestHasStairs == true) l.navStairs,
                        ].join(' · '),
                        style: const TextStyle(color: Color(0xff625a72)),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        DirectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AccessibilityBadge(status: route.accessibilityStatus),
              if (route.accessibilityStatus == AccessibilityStatus.unknown)
                Text(l.verifyRoute),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  if (route.stairsPresent != null)
                    Text(
                      route.stairsPresent! ? l.navStairs : l.navNoKnownStairs,
                    ),
                  if (route.rampsAvailable != null)
                    Text('${l.navRamps} · ${route.rampsAvailable}'),
                  if (route.unknownSegments != null)
                    Text('${l.navUnknownSegments} · ${route.unknownSegments}'),
                ],
              ),
              if (route.maxSlopePercent != null) ...[
                const SizedBox(height: 8),
                Text(
                  route.slopeEstimated
                      ? l.routeSlopeEstimated(
                          route.maxSlopePercent!.toStringAsFixed(1),
                        )
                      : l.routeSlopeMax(
                          route.maxSlopePercent!.toStringAsFixed(1),
                        ),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if ((route.steepM ?? 0) > 0)
                  Text(l.routeSlopeSteep(route.steepM.toString())),
                if (route.shortestMaxSlopePercent != null &&
                    route.shortestMaxSlopePercent! - route.maxSlopePercent! >=
                        3)
                  Text(
                    l.routeSlopeAvoided(
                      route.shortestMaxSlopePercent!.toStringAsFixed(0),
                    ),
                  ),
              ],
              if ((route.roughM ?? 0) > 0)
                Text(l.routeRough(route.roughM.toString())),
            ],
          ),
        ),
        DirectionCard(
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(
              l.navSteps,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            children: [
              if (route.instructions.isEmpty)
                Text(l.navNoSteps)
              else ...[
                if (Localizations.localeOf(context).languageCode != 'en')
                  Text(l.navDirectionsEnglish),
                for (final instruction in route.instructions)
                  NavigationInstruction(instruction: instruction),
              ],
            ],
          ),
        ),
      ],
    );
  }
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
