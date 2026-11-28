import 'package:flutter/material.dart';

import '../models/route_model.dart';

class AccessibilityBadge extends StatelessWidget {
  const AccessibilityBadge({super.key, required this.status});
  final AccessibilityStatus status;

  @override
  Widget build(BuildContext context) => Chip(
    label: Text(switch (status) {
      AccessibilityStatus.verifiedForProfile => 'Verified for profile',
      AccessibilityStatus.inaccessible => 'Accessibility requirements unmet',
      AccessibilityStatus.unknown => 'Accessibility unknown',
    }),
  );
}
