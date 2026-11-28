import 'package:flutter/material.dart';

import '../models/route_model.dart';
import 'accessibility_badge.dart';

class RouteCard extends StatelessWidget {
  const RouteCard({super.key, required this.route});
  final RouteModel route;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${route.distanceM} m · ${route.estimatedDurationMin} min'),
          AccessibilityBadge(status: route.accessibilityStatus),
        ],
      ),
    ),
  );
}
