import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../models/voice_intent.dart';
import '../providers/app_provider.dart';
import '../providers/voice_provider.dart';

class VoiceCommandButton extends StatefulWidget {
  const VoiceCommandButton({super.key, required this.onCommand});
  final ValueChanged<VoiceIntent> onCommand;

  @override
  State<VoiceCommandButton> createState() => _VoiceCommandButtonState();
}

class _VoiceCommandButtonState extends State<VoiceCommandButton> {
  bool busy = false;
  String? clarificationNotice;

  Future<void> submit() async {
    if (busy) return;
    final voice = context.read<VoiceProvider>();
    final language = context.read<AppProvider>().locale.toLanguageTag();
    final transcript = voice.transcript;
    final l = AppLocalizations.of(context)!;
    setState(() {
      busy = true;
      clarificationNotice = null;
    });
    try {
      final pending = voice.interpret(language);
      unawaited(voice.signalSent());
      final command = await pending;
      if (!mounted || transcript != voice.transcript) return;
      if (command.intent == IntentType.unknown) {
        clarificationNotice = command.clarification == 'facility'
            ? l.voiceClarifyFacility
            : l.voiceClarifyCommand;
      } else {
        widget.onCommand(command);
      }
    } catch (_) {
      clarificationNotice = l.voiceCommandUnavailable;
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final voice = context.watch<VoiceProvider>();
    return Column(
      children: [
        FilledButton(
          onPressed:
              busy ||
                  voice.transcript.isEmpty ||
                  voice.state == VoiceState.listening ||
                  voice.state == VoiceState.processing
              ? null
              : submit,
          child: Text(AppLocalizations.of(context)!.useVoiceChoice),
        ),
        if (clarificationNotice case final notice?)
          Semantics(liveRegion: true, child: Text(notice)),
      ],
    );
  }
}

void showVoiceNotice(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

/// The screen a spoken page name opens. `home` and `back` are handled separately.
String? voicePageRoute(String? page) => switch (page) {
  'settings' => '/settings',
  'contacts' => '/contacts',
  'profile' => '/profile',
  'journeys' => '/journey-sharing',
  'facilities' => '/facilities',
  'transport' => '/transport',
  'assistant' => '/assistant',
  'destination' => '/destination',
  _ => null,
};

String? voicePageLabel(AppLocalizations l, String? page) => switch (page) {
  'settings' => l.settingsTab,
  'contacts' => l.emergencyContacts,
  'profile' => l.profileMedical,
  'journeys' => l.journeysTab,
  'facilities' => l.nearbyFacilities,
  'transport' => l.publicTransport,
  'assistant' => l.talkAssistant,
  'destination' => l.navigateTab,
  'home' => l.homeTab,
  _ => null,
};

void _openPage(BuildContext context, VoiceIntent intent) {
  final l = AppLocalizations.of(context)!;
  final navigator = Navigator.of(context);
  final voice = context.read<VoiceProvider>();
  final language = context.read<AppProvider>().locale.toLanguageTag();
  final page = intent.page;
  if (page == 'back') {
    unawaited(navigator.maybePop());
    unawaited(voice.speak(l.voiceGoingBack, language));
    return;
  }
  if (page == 'home') {
    unawaited(navigator.pushNamedAndRemoveUntil('/home', (route) => false));
    unawaited(voice.speak(l.voiceOpening(l.homeTab), language));
    return;
  }
  final route = voicePageRoute(page);
  if (route == null) {
    showVoiceNotice(context, l.voiceClarifyCommand);
    return;
  }
  const takesIntent = {'destination', 'facilities', 'transport'};
  unawaited(
    navigator.pushNamed(
      route,
      arguments: takesIntent.contains(page) ? intent : null,
    ),
  );
  unawaited(voice.speak(l.voiceOpening(voicePageLabel(l, page)!), language));
}

void runVoiceCommand(BuildContext context, VoiceIntent voiceIntent) {
  final l = AppLocalizations.of(context)!;
  final navigator = Navigator.of(context);
  final voice = context.read<VoiceProvider>();
  switch (voiceIntent.intent) {
    case IntentType.navigate:
    case IntentType.routeQuery:
      unawaited(navigator.pushNamed('/destination', arguments: voiceIntent));
    case IntentType.findFacility:
      unawaited(navigator.pushNamed('/facilities', arguments: voiceIntent));
    case IntentType.findTransport:
      unawaited(navigator.pushNamed('/transport', arguments: voiceIntent));
    case IntentType.medicalId:
      unawaited(navigator.pushNamed('/profile'));
    case IntentType.openPage:
      _openPage(context, voiceIntent);
    case IntentType.emergencySos:
      // Only open the existing SOS screen. The transcript never submits an incident.
      unawaited(navigator.pushNamed('/sos'));
    case IntentType.repeatInstruction:
      unawaited(
        voice.repeatInstruction().then((repeated) {
          if (!repeated && context.mounted) {
            showVoiceNotice(context, l.voiceNoInstruction);
          }
        }),
      );
    default:
      showVoiceNotice(context, l.voiceClarifyCommand);
  }
}
