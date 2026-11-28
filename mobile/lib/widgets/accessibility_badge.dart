import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';

import '../models/route_model.dart';

class AccessibilityBadge extends StatelessWidget {
  const AccessibilityBadge({super.key, required this.status});
  final AccessibilityStatus status;

  @override
  Widget build(BuildContext context) => Chip(
    label: Text(switch (status) {
      AccessibilityStatus.verifiedForProfile => AppLocalizations.of(
        context,
      )!.verifiedForProfile,
      AccessibilityStatus.inaccessible => AppLocalizations.of(
        context,
      )!.requirementsUnmet,
      AccessibilityStatus.unknown => AppLocalizations.of(
        context,
      )!.accessUnknown,
    }),
  );
}
