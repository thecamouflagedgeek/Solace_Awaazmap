import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../models/voice_intent.dart';
import '../providers/app_provider.dart';
import '../providers/voice_provider.dart';
import 'voice_button.dart';

typedef VoiceCommandHandler = Future<void> Function(
  VoiceIntent command,
  String transcript,
);

/// A quick link shown in the panel for people who prefer not to speak.
typedef VoiceShortcut = (IconData, String, String);

Future<void> showVoiceCommandPanel(
  BuildContext context, {
  required VoiceCommandHandler onCommand,
  String? title,
  bool autoListen = false,
  bool showExamples = false,
  List<VoiceShortcut> shortcuts = const [],
}) async {
  final route = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _VoiceCommandPanel(
      onCommand: onCommand,
      title: title,
      autoListen: autoListen,
      showExamples: showExamples,
      shortcuts: shortcuts,
    ),
  );
  if (context.mounted && route != null) {
    unawaited(Navigator.pushNamed(context, route));
  }
}

Future<bool> requestVoiceConfirmation(
  BuildContext context,
  String question,
) async {
  final voice = context.read<VoiceProvider>();
  final language = context.read<AppProvider>().locale.toLanguageTag();
  await voice.speak(question, language);
  if (!context.mounted) return false;
  return await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Please confirm by voice'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(question),
              VoiceButton(
                cancelOnRouteExit: false,
                onTranscript: (transcript) async {
                  try {
                    unawaited(voice.signalSent());
                    final result = await voice.interpret(language);
                    if (!dialog.mounted) return;
                    if (result.intent == IntentType.startNavigation) {
                      Navigator.pop(dialog, true);
                    } else if (result.intent == IntentType.decline ||
                        result.intent == IntentType.stopNavigation) {
                      Navigator.pop(dialog, false);
                    } else {
                      await voice.speak(
                        AppLocalizations.of(dialog)!.voiceClarifyCommand,
                        language,
                      );
                    }
                  } catch (_) {
                    if (dialog.mounted) Navigator.pop(dialog, false);
                  }
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(MaterialLocalizations.of(dialog).cancelButtonLabel),
            ),
          ],
        ),
      ) ??
      false;
}

class _VoiceCommandPanel extends StatefulWidget {
  const _VoiceCommandPanel({
    required this.onCommand,
    this.title,
    this.autoListen = false,
    this.showExamples = false,
    this.shortcuts = const [],
  });
  final VoiceCommandHandler onCommand;
  final String? title;
  final bool autoListen, showExamples;
  final List<VoiceShortcut> shortcuts;

  @override
  State<_VoiceCommandPanel> createState() => _VoiceCommandPanelState();
}

class _VoiceCommandPanelState extends State<_VoiceCommandPanel> {
  bool _interpreting = false;
  String? _message;
  Future<void> _onTranscript(String transcript) async {
    if (_interpreting) return;
    setState(() {
      _interpreting = true;
      _message = null;
    });
    final voice = context.read<VoiceProvider>();
    final language = context.read<AppProvider>().locale.toLanguageTag();
    unawaited(voice.signalSent());
    try {
      final command = await voice.interpret(language);
      if (!mounted) return;
      if (command.intent == IntentType.unknown) {
        final l = AppLocalizations.of(context)!;
        _message = command.clarification == 'facility'
            ? l.voiceClarifyFacility
            : l.voiceClarifyCommand;
        unawaited(voice.speak(_message!, language));
      } else {
        Navigator.pop(context);
        await widget.onCommand(command, transcript);
      }
    } catch (_) {
      if (mounted) {
        _message = AppLocalizations.of(context)!.voiceCommandUnavailable;
        unawaited(voice.speak(_message!, language));
      }
    } finally {
      if (mounted) setState(() => _interpreting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final voice = context.watch<VoiceProvider>();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          24,
          2,
          24,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.title ?? l.voice,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              widget.showExamples ? l.voiceExamples : l.voiceTypeCommand,
              textAlign: TextAlign.center,
            ),
            VoiceButton(
              cancelOnRouteExit: false,
              onTranscript: _onTranscript,
              autoStart: widget.autoListen,
              allowText: widget.showExamples,
            ),
            if (voice.transcript.isNotEmpty)
              Semantics(liveRegion: true, child: Text(voice.transcript)),
            if (_interpreting) const LinearProgressIndicator(),
            if (_message != null)
              Semantics(liveRegion: true, child: Text(_message!)),
            for (final shortcut in widget.shortcuts)
              ListTile(
                leading: Icon(shortcut.$1),
                title: Text(shortcut.$2),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(context, shortcut.$3),
              ),
          ],
        ),
      ),
    );
  }
}
