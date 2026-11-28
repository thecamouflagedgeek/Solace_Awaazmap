import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';

import 'package:provider/provider.dart';

import '../providers/voice_provider.dart';
import '../models/voice_intent.dart';
import '../widgets/account_forms.dart';
import '../providers/app_provider.dart';
import '../widgets/design.dart';
import 'route_preview_screen.dart';
import 'voice_choice.dart';

class DestinationScreen extends StatefulWidget {
  const DestinationScreen({super.key});

  @override
  State<DestinationScreen> createState() => _DestinationScreenState();
}

class _DestinationScreenState extends State<DestinationScreen> {
  final destination = TextEditingController();
  bool transit = false;
  late bool stepFree;
  bool avoidSteep = false;
  VoiceIntent? command;
  bool _readArguments = false;

  @override
  void initState() {
    super.initState();
    stepFree = context.read<AppProvider>().preferStepFree;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_readArguments) return;
    _readArguments = true;
    final argument = ModalRoute.of(context)?.settings.arguments;
    if (argument is VoiceIntent) {
      command = argument;
      destination.text = argument.destination ?? '';
      stepFree = stepFree || argument.requirements.contains('step_free');
      avoidSteep = argument.requirements.contains('avoid_steep_slopes');
    }
  }

  @override
  void dispose() {
    destination.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DesignPage(
    title: AppLocalizations.of(context)!.planRoute,
    bottom: const MainTabs(selected: 1),
    children: [
      Text(
        AppLocalizations.of(context)!.whereHeaded,
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      Surface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              decoration: InputDecoration(
                labelText: AppLocalizations.of(context)!.startingPoint,
                prefixIcon: Icon(Icons.my_location),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: destination,
              decoration: InputDecoration(
                labelText: AppLocalizations.of(context)!.destinationLandmark,
                prefixIcon: Icon(Icons.location_on_outlined),
              ),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => showVoiceEntry(context, destination),
              icon: const Icon(Icons.mic_none),
              label: Text(AppLocalizations.of(context)!.voiceDestination),
            ),
          ],
        ),
      ),
      SegmentedButton<bool>(
        segments: [
          ButtonSegment(
            value: false,
            label: Text(AppLocalizations.of(context)!.walking),
            icon: Icon(Icons.directions_walk),
          ),
          ButtonSegment(
            value: true,
            label: Text(AppLocalizations.of(context)!.transit),
            icon: Icon(Icons.train_outlined),
          ),
        ],
        selected: {transit},
        onSelectionChanged: (selection) =>
            setState(() => transit = selection.single),
      ),
      Surface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              AppLocalizations.of(context)!.accessRequirements,
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            CheckboxListTile(
              value: stepFree,
              title: Text(AppLocalizations.of(context)!.stepFree),
              onChanged: (value) => setState(() => stepFree = value ?? false),
            ),
            CheckboxListTile(
              value: avoidSteep,
              title: Text(AppLocalizations.of(context)!.avoidSlopes),
              onChanged: (value) => setState(() => avoidSteep = value ?? false),
            ),
          ],
        ),
      ),
      if (command?.clarification == 'destination')
        Text(AppLocalizations.of(context)!.voiceClarifyDestination),
      if (command != null)
        Wrap(
          spacing: 6,
          children: [
            for (final requirement in command!.requirements)
              if (requirement != 'step_free' &&
                  requirement != 'avoid_steep_slopes')
                Chip(
                  label: Text(
                    accountOption(requirement, AppLocalizations.of(context)!),
                  ),
                ),
          ],
        ),
      Text(AppLocalizations.of(context)!.routesUnavailable),
      FilledButton.icon(
        onPressed: () => Navigator.pushNamed(
          context,
          '/route-preview',
          arguments: RoutePreviewOptions(
            destination.text.trim(),
            transit,
            stepFree,
            avoidSteep,
          ),
        ),
        icon: const Icon(Icons.map_outlined),
        label: Text(AppLocalizations.of(context)!.viewSampleRoute),
      ),
    ],
  );
}

Future<void> showVoiceEntry(
  BuildContext context,
  TextEditingController destination,
) async {
  final voice = context.read<VoiceProvider>();
  final accepted = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (_) => const VoiceEntrySheet(),
  );
  final transcript = voice.transcript.trim();
  unawaited(voice.stop());
  if (context.mounted && accepted == true && transcript.isNotEmpty) {
    destination.text = transcript;
  }
}
