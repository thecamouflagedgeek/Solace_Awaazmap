import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';

import '../widgets/design.dart';
import '../widgets/language_selector.dart';
import '../widgets/voice_button.dart';

class AssistantScreen extends StatelessWidget {
  const AssistantScreen({super.key});

  @override
  Widget build(BuildContext context) => DesignPage(
    title: 'Awaaz AI',
    children: [
      LanguageSelector(),
      Surface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              AppLocalizations.of(context)!.askMobility,
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
            ),
            SizedBox(height: 8),
            Text(AppLocalizations.of(context)!.assistantAvailability),
            VoiceButton(),
          ],
        ),
      ),
      FeatureLink(
        Icons.local_hospital_outlined,
        AppLocalizations.of(context)!.findFacility,
        '/facilities',
      ),
      FeatureLink(
        Icons.train_outlined,
        AppLocalizations.of(context)!.checkStation,
        '/transport',
      ),
      FeatureLink(
        Icons.emergency_outlined,
        AppLocalizations.of(context)!.needHelp,
        '/sos',
      ),
    ],
  );
}
