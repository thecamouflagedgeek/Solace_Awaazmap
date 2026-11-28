import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../widgets/language_selector.dart';
import 'development_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => DevelopmentScreen(
    title: AppLocalizations.of(context)!.settings,
    content: const LanguageSelector(),
  );
}
