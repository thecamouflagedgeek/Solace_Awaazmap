import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import 'development_screen.dart';

class DestinationScreen extends StatelessWidget {
  const DestinationScreen({super.key});

  @override
  Widget build(BuildContext context) => DevelopmentScreen(
    title: AppLocalizations.of(context)!.destination,
    content: TextField(
      textInputAction: TextInputAction.done,
      decoration: InputDecoration(
        labelText: AppLocalizations.of(context)!.destination,
      ),
    ),
  );
}
