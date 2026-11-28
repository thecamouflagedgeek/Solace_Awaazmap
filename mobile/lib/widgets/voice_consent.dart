import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/voice_provider.dart';

Future<bool> authorizeVoice(BuildContext context) async {
  final voice = context.read<VoiceProvider>();
  if (voice.cloud == null || voice.cloudEnabled) return true;
  final l = AppLocalizations.of(context)!;
  final allowed = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(l.voiceStartTitle),
      content: Text(l.voiceStartNotice),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog, false),
          child: Text(MaterialLocalizations.of(dialog).cancelButtonLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog, true),
          child: Text(l.voiceContinue),
        ),
      ],
    ),
  );
  if (allowed != true || !context.mounted) return false;
  return voice.authorizeCloud();
}

Future<void> speakWithConsent(
  BuildContext context,
  String text,
  String language, {
  bool instruction = false,
}) async {
  final voice = context.read<VoiceProvider>();
  if (await authorizeVoice(context) && context.mounted) {
    await voice.speak(text, language, instruction: instruction);
  }
}
