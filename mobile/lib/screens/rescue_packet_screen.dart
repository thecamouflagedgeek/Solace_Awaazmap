import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';

import '../widgets/design.dart';

class RescuePacketScreen extends StatelessWidget {
  const RescuePacketScreen({super.key});

  @override
  Widget build(BuildContext context) => DesignPage(
    title: AppLocalizations.of(context)!.rescueInfo,
    children: [
      Surface(child: Text(AppLocalizations.of(context)!.rescueUnavailable)),
    ],
  );
}
