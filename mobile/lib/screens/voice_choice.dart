import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';

import 'package:provider/provider.dart';

import '../providers/app_provider.dart';
import '../providers/voice_provider.dart';
import '../widgets/voice_consent.dart';
import '../widgets/design.dart';
import '../widgets/voice_button.dart';
import '../widgets/voice_commands.dart';
import '../models/voice_intent.dart';

Future<void> showVoiceChoice(BuildContext context) async {
  final voice = context.read<VoiceProvider>();
  final route = await showModalBottomSheet<Object>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _VoiceChoice(),
  );
  unawaited(voice.stop());
  if (!context.mounted) return;
  if (route is VoiceIntent) {
    if (route.intent == IntentType.repeatInstruction) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) runVoiceCommand(context, route);
      });
    } else {
      runVoiceCommand(context, route);
    }
  }
  if (route is String) Navigator.pushNamed(context, route);
}

class _VoiceChoice extends StatelessWidget {
  const _VoiceChoice();

  @override
  Widget build(BuildContext context) {
    final language = context.watch<AppProvider>().locale.toLanguageTag();
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              AppLocalizations.of(context)!.helpPrompt,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 12),
            for (final option in [
              (
                Icons.record_voice_over_outlined,
                AppLocalizations.of(context)!.talkAssistant,
                '/assistant',
              ),
              (
                Icons.near_me_outlined,
                AppLocalizations.of(context)!.navigateSomewhere,
                '/destination',
              ),
            ])
              ListTile(
                leading: IconTile(option.$1),
                title: Text(option.$2),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(context, option.$3),
              ),
            TextButton.icon(
              onPressed: () => speakWithConsent(
                context,
                AppLocalizations.of(context)!.spokenChoices,
                language,
              ),
              icon: const Icon(Icons.volume_up_outlined),
              label: Text(AppLocalizations.of(context)!.readOptions),
            ),
            const VoiceButton(allowText: true),
            VoiceCommandButton(
              onCommand: (command) => Navigator.pop(context, command),
            ),
          ],
        ),
      ),
    );
  }
}

class VoiceEntrySheet extends StatelessWidget {
  const VoiceEntrySheet({super.key});

  @override
  Widget build(BuildContext context) {
    final voice = context.watch<VoiceProvider>();
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              AppLocalizations.of(context)!.speakDestination,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const VoiceButton(allowText: true),
            FilledButton(
              onPressed:
                  voice.transcript.trim().isEmpty ||
                      voice.state != VoiceState.idle
                  ? null
                  : () => Navigator.pop(context, true),
              child: Text(AppLocalizations.of(context)!.useDestination),
            ),
          ],
        ),
      ),
    );
  }
}
