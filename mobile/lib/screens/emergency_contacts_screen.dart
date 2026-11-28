import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import 'development_screen.dart';

class EmergencyContactsScreen extends StatelessWidget {
  const EmergencyContactsScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      DevelopmentScreen(title: AppLocalizations.of(context)!.contacts);
}
