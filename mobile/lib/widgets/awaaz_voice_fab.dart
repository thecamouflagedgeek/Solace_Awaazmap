import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/app_provider.dart';
import '../providers/voice_provider.dart';
import 'voice_command_panel.dart';

/// Page-level entry point into the shared Awaaz AI voice command pipeline.
class AwaazVoiceFab extends StatelessWidget {
  const AwaazVoiceFab({super.key, required this.onCommand});

  final VoiceCommandHandler onCommand;

  @override
  Widget build(BuildContext context) => FloatingActionButton(
    tooltip: 'Ask Awaaz AI',
    backgroundColor: const Color(0xff151619),
    foregroundColor: Colors.white,
    elevation: 6,
    onPressed: () => showVoiceCommandPanel(context, onCommand: onCommand),
    child: const Icon(Icons.mic_rounded, size: 25),
  );
}

Future<void> speakPageResponse(BuildContext context, String text) async {
  if (!context.mounted || text.trim().isEmpty) return;
  final language = context.read<AppProvider>().locale.toLanguageTag();
  await context.read<VoiceProvider>().speak(text, language);
}
