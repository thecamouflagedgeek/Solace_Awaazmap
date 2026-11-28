import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/app_provider.dart';
import '../providers/voice_provider.dart';

final voiceRouteObserver = RouteObserver<ModalRoute<dynamic>>();

class VoiceButton extends StatefulWidget {
  const VoiceButton({super.key});

  @override
  State<VoiceButton> createState() => _VoiceButtonState();
}

class _VoiceButtonState extends State<VoiceButton> with RouteAware {
  late VoiceProvider _voice;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _voice = context.read<VoiceProvider>();
    final route = ModalRoute.of(context);
    if (route != null) voiceRouteObserver.subscribe(this, route);
  }

  @override
  void didPushNext() => _stop();

  @override
  void didPop() => _stop();

  void _stop() {
    final voice = _voice;
    // Let modal callers read the confirmed transcript before clearing it.
    WidgetsBinding.instance.addPostFrameCallback((_) => voice.stop());
  }

  @override
  void dispose() {
    voiceRouteObserver.unsubscribe(this);
    super.dispose();
  }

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
          style: FilledButton.styleFrom(
            minimumSize: const Size(76, 76),
            backgroundColor: const Color(0xffffc323),
            foregroundColor: const Color(0xff151619),
          ),
          onPressed: voice.state == VoiceState.processing
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  voice.toggle(language);
                },
          child: Icon(
            listening ? Icons.stop : Icons.mic,
            size: 36,
            semanticLabel: listening
                ? AppLocalizations.of(context)!.stopMicrophone
                : strings.voice,
          ),
        ),
        Semantics(
          liveRegion: true,
          child: Text(switch (voice.feedback) {
            VoiceFeedback.stopRecognition => strings.stopRecognition,
            VoiceFeedback.micPermission => strings.micPermission,
            VoiceFeedback.recognitionFailed => strings.recognitionFailed,
            VoiceFeedback.recognitionUnavailable =>
              strings.recognitionUnavailable,
            VoiceFeedback.speechLocaleUnavailable =>
              strings.speechLocaleUnavailable,
            VoiceFeedback.startRecognition => strings.startRecognition,
            VoiceFeedback.ttsUnavailable => strings.ttsUnavailable,
            null => switch (voice.state) {
              VoiceState.listening => AppLocalizations.of(context)!.listening,
              VoiceState.processing => AppLocalizations.of(
                context,
              )!.preparingSpeech,
              _ => strings.microphoneTest,
            },
          }),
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
