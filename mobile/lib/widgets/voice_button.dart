import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/app_provider.dart';
import '../providers/voice_provider.dart';

final voiceRouteObserver = RouteObserver<ModalRoute<dynamic>>();

class VoiceButton extends StatefulWidget {
  const VoiceButton({
    super.key,
    this.allowText = false,
    this.compact = false,
    this.onTranscript,
    this.enabled = true,
    this.onEnable,
    this.cancelOnRouteExit = true,
    this.autoStart = false,
  });
  final bool allowText, compact, autoStart;
  final bool enabled;
  final ValueChanged<String>? onTranscript;
  final VoidCallback? onEnable;
  final bool cancelOnRouteExit;

  @override
  State<VoiceButton> createState() => _VoiceButtonState();
}

class _VoiceButtonState extends State<VoiceButton> with RouteAware {
  VoiceProvider? _subscribed;
  String _delivered = '';
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    if (widget.autoStart) {
      // Start listening as soon as the panel is on screen. A failure (no permission, no
      // speech service) just leaves the mic button for the user to press.
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted || !widget.enabled || widget.onEnable != null) return;
        try {
          await _toggle(
            context.read<VoiceProvider>(),
            context.read<AppProvider>().locale.toLanguageTag(),
          );
        } on Exception {
          // leave the button available
        }
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final voice = context.read<VoiceProvider>();
    if (_subscribed != voice) {
      _subscribed?.removeListener(_deliver);
      _subscribed = voice;
      voice.addListener(_deliver);
    }
    final route = ModalRoute.of(context);
    if (route != null) voiceRouteObserver.subscribe(this, route);
  }

  bool _retriedOnDevice = false;

  void _deliver() {
    final voice = _subscribed!;
    // The spoken-command panel was opened by the person to talk, so when cloud
    // transcription fails it listens again on the device instead of asking for another tap.
    if (widget.autoStart &&
        !_retriedOnDevice &&
        voice.state == VoiceState.error &&
        voice.feedback == VoiceFeedback.cloudFallback) {
      _retriedOnDevice = true;
      unawaited(
        _toggle(voice, context.read<AppProvider>().locale.toLanguageTag()),
      );
      return;
    }
    if (voice.transcript.isEmpty) _delivered = '';
    if (widget.enabled &&
        widget.onEnable == null &&
        voice.state == VoiceState.idle &&
        voice.transcript.isNotEmpty &&
        voice.transcript != _delivered &&
        widget.onTranscript != null) {
      _delivered = voice.transcript;
      widget.onTranscript!(_delivered);
    }
  }

  Future<void> _toggle(VoiceProvider voice, String language) async {
    if (_starting) return;
    _starting = true;
    try {
      unawaited(HapticFeedback.selectionClick());
      await voice.toggle(language);
    } finally {
      _starting = false;
    }
  }

  @override
  void didPushNext() {
    if (widget.cancelOnRouteExit) _stop();
  }

  @override
  void didPop() {
    if (widget.cancelOnRouteExit) _stop();
  }

  void _stop() {
    final voice = _subscribed!;
    // Let modal callers read the confirmed transcript before clearing it.
    WidgetsBinding.instance.addPostFrameCallback((_) => voice.stop());
  }

  @override
  void dispose() {
    final voice = _subscribed;
    if (!widget.cancelOnRouteExit &&
        (voice?.state == VoiceState.listening ||
            voice?.state == VoiceState.processing)) {
      // The widget tree is locked while disposing, so stop on the next microtask.
      unawaited(Future<void>.microtask(() => voice?.stop()));
    }
    _subscribed?.removeListener(_deliver);
    voiceRouteObserver.unsubscribe(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final voice = context.watch<VoiceProvider>();
    final language = context.watch<AppProvider>().locale.toLanguageTag();
    final locked = widget.onEnable != null;
    final listening = !locked && voice.state == VoiceState.listening;
    final processing = !locked && voice.state == VoiceState.processing;
    final idle = !processing && !listening;
    return Column(
      children: [
        const SizedBox(height: 16),
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size(76, 76),
            backgroundColor: const Color(0xffffc323),
            foregroundColor: const Color(0xff151619),
          ),
          onPressed: !widget.enabled || processing
              ? null
              : widget.onEnable ?? () => _toggle(voice, language),
          child: Icon(
            listening ? Icons.stop : Icons.mic,
            size: 36,
            semanticLabel: locked
                ? strings.voiceConsentSettings
                : listening
                ? AppLocalizations.of(context)!.stopMicrophone
                : strings.voice,
          ),
        ),
        Semantics(
          liveRegion: true,
          child: Text(
            locked
                ? strings.voiceConsentSettings
                : switch (voice.feedback) {
                    VoiceFeedback.stopRecognition => strings.stopRecognition,
                    VoiceFeedback.micPermission => strings.micPermission,
                    VoiceFeedback.recognitionFailed =>
                      strings.recognitionFailed,
                    VoiceFeedback.recognitionUnavailable =>
                      strings.recognitionUnavailable,
                    VoiceFeedback.speechLocaleUnavailable =>
                      strings.speechLocaleUnavailable,
                    VoiceFeedback.startRecognition => strings.startRecognition,
                    VoiceFeedback.ttsUnavailable => strings.ttsUnavailable,
                    VoiceFeedback.cloudFallback => strings.voiceCloudFallback,
                    null => switch (voice.state) {
                      VoiceState.listening => AppLocalizations.of(
                        context,
                      )!.listening,
                      VoiceState.processing => AppLocalizations.of(
                        context,
                      )!.preparingSpeech,
                      _ => strings.voiceChatMic,
                    },
                  },
          ),
        ),
        if (listening || processing)
          TextButton(
            onPressed: voice.stop,
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
        if (!widget.compact && voice.transcript.isNotEmpty)
          SelectableText(voice.transcript),
        if (widget.allowText)
          TextField(
            maxLength: 500,
            onChanged: voice.enterText,
            enabled: idle,
            decoration: InputDecoration(labelText: strings.voiceTypeCommand),
          ),
        if (!widget.compact && voice.canReplay)
          Wrap(
            children: [
              TextButton(
                onPressed: idle ? voice.replay : null,
                child: Text(strings.voiceReplay),
              ),
              TextButton(
                onPressed: voice.stopSpeaking,
                child: Text(strings.voiceStopPlayback),
              ),
            ],
          ),
        if (voice.needsSettings)
          TextButton(
            onPressed: voice.permissions.openSettings,
            child: Text(strings.settings),
          ),
      ],
    );
  }
}
