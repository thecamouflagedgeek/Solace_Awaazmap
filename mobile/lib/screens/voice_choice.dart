import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';

import 'package:provider/provider.dart';

import '../providers/app_provider.dart';
import '../providers/voice_provider.dart';
import '../widgets/design.dart';
import '../widgets/voice_button.dart';

Future<void> showVoiceChoice(BuildContext context) async {
  final voice = context.read<VoiceProvider>();
  final route = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _VoiceChoice(),
  );
  unawaited(voice.stop());
  if (context.mounted && route != null) Navigator.pushNamed(context, route);
}

class _VoiceChoice extends StatelessWidget {
  const _VoiceChoice();

  @override
  Widget build(BuildContext context) {
    final voice = context.watch<VoiceProvider>();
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
              onPressed: () => voice.speak(
                AppLocalizations.of(context)!.spokenChoices,
                language,
              ),
              icon: const Icon(Icons.volume_up_outlined),
              label: Text(AppLocalizations.of(context)!.readOptions),
            ),
            const VoiceButton(),
            if (voice.transcript.trim().isNotEmpty)
              FilledButton(
                onPressed: () {
                  final words = voice.transcript.toLowerCase();
                  if (words.contains('assistant') ||
                      words.contains('सहायक') ||
                      words.contains('सहाय्यक')) {
                    Navigator.pop(context, '/assistant');
                  } else if (words.contains('navigate') ||
                      words.contains('नेविगेट') ||
                      words.contains('मार्गदर्शन') ||
                      words.contains('मार्ग')) {
                    Navigator.pop(context, '/destination');
                  }
                },
                child: Text(AppLocalizations.of(context)!.useVoiceChoice),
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
            const VoiceButton(),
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
