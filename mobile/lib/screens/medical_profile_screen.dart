import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import 'development_screen.dart';

class MedicalProfileScreen extends StatelessWidget {
  const MedicalProfileScreen({super.key});

  @override
  Widget build(BuildContext context) => DevelopmentScreen(
    title: AppLocalizations.of(context)!.profile,
    content: TextButton(
      onPressed: () => Navigator.pushNamed(context, '/contacts'),
      child: Text(AppLocalizations.of(context)!.contacts),
    ),
  );
}
