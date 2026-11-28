import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/app_theme.dart';
import '../l10n/app_localizations.dart';
import '../providers/emergency_provider.dart';
import '../services/emergency_service.dart';
import '../widgets/design.dart';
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
    return DesignPage(
      title: AppLocalizations.of(context)!.sos,
      showSos: false,
      children: [
        Surface(
          color: const Color(0xffffe9e5),
          child: Column(
            children: [
              const Icon(
                Icons.emergency_outlined,
                size: 56,
                color: emergencyRed,
              ),
              Text(
                AppLocalizations.of(context)!.emergencyAssistance,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 9),
              Text(
                AppLocalizations.of(context)!.emergencyTestMode,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 13),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: emergencyRed),
                onPressed: emergency.busy ? null : emergency.simulate,
                icon: const Icon(Icons.sos),
                label: Text(AppLocalizations.of(context)!.runSos),
              ),
              if (emergency.busy)
                LoadingIndicator(
                  label: AppLocalizations.of(context)!.simulatingSos,
                ),
              if (emergency.failed)
                ErrorState(
                  message: AppLocalizations.of(context)!.simulationUnavailable,
                ),
              if (emergency.incident case final incident?)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    AppLocalizations.of(context)!
                        .simulationIncident(incident.id),
                  ),
                ),
            ],
          ),
        ),
        Surface(
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: IconTile(Icons.call_outlined),
            title: Text(AppLocalizations.of(context)!.emergencyServices),
            subtitle: Text(AppLocalizations.of(context)!.emergencyDialDisabled),
          ),
        ),
        FeatureLink(
          Icons.medical_information_outlined,
          AppLocalizations.of(context)!.rescueInfo,
          '/rescue-packet',
        ),
        FeatureLink(
          Icons.contacts_outlined,
          AppLocalizations.of(context)!.manageContacts,
          '/contacts',
        ),
      ],
    );
  }
}
