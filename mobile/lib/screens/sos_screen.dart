import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/emergency_provider.dart';
import '../services/emergency_service.dart';
import '../widgets/error_state.dart';
import '../widgets/loading_indicator.dart';

class SosScreen extends StatelessWidget {
  const SosScreen({super.key});

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider(
    create: (_) => EmergencyProvider(context.read<EmergencyService>()),
    child: const _SosContent(),
  );
}

class _SosContent extends StatelessWidget {
  const _SosContent();

  @override
  Widget build(BuildContext context) {
    final emergency = context.watch<EmergencyProvider>();
    return Scaffold(
      appBar: AppBar(title: Text(AppLocalizations.of(context)!.sos)),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('Emergency test mode. Calls and alerts are disabled.'),
          FilledButton(
            onPressed: emergency.busy ? null : emergency.simulate,
            child: const Text('Run simulated SOS'),
          ),
          if (emergency.busy) const LoadingIndicator(label: 'Simulating SOS'),
          if (emergency.failed)
            const ErrorState(
              message: 'Simulation unavailable. Check backend connectivity.',
            ),
          if (emergency.incident case final incident?)
            Semantics(
              liveRegion: true,
              child: Text('Incident ${incident.id}: simulated.'),
            ),
        ],
      ),
    );
  }
}
