import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/app_provider.dart';
import '../providers/voice_provider.dart';

class VoiceButton extends StatelessWidget {
  const VoiceButton({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final voice = context.watch<VoiceProvider>();
    final language = context.watch<AppProvider>().locale.toLanguageTag();
    final listening = voice.state == VoiceState.listening;
    final idle = voice.state != VoiceState.processing && !listening;
    return Column(
      children: [
        const SizedBox(height: 16),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(88, 88)),
          onPressed: voice.state == VoiceState.processing
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  voice.toggle(language);
                },
          child: Icon(
            listening ? Icons.stop : Icons.mic,
            size: 36,
            semanticLabel: listening ? 'Stop microphone test' : strings.voice,
          ),
        ),
        Semantics(
          liveRegion: true,
          child: Text(
            voice.message ??
                switch (voice.state) {
                  VoiceState.listening => 'Listening…',
                  VoiceState.processing => 'Preparing speech test…',
                  _ => 'Microphone test',
                },
          ),
        ),
        if (voice.transcript.isNotEmpty) SelectableText(voice.transcript),
        if (voice.needsSettings)
          TextButton(
            onPressed: voice.permissions.openSettings,
            child: Text(strings.settings),
          ),
        TextButton(
          onPressed: idle ? () => voice.speak(strings.tagline, language) : null,
          child: Text(strings.speak),
        ),
      ],
    );
  }
}
