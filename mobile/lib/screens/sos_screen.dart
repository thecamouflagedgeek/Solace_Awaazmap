import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/app_theme.dart';
import '../l10n/app_localizations.dart';
import '../providers/emergency_provider.dart';
import '../services/emergency_service.dart';
import '../services/sos_siren.dart';
import '../widgets/design.dart';
import '../widgets/error_state.dart';
import '../widgets/loading_indicator.dart';
import '../widgets/voice_button.dart' show voiceRouteObserver;

class SosScreen extends StatelessWidget {
  const SosScreen({super.key, this.createSiren});
  final SosSiren Function()? createSiren;

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider(
    create: (_) => EmergencyProvider(
      context.read<EmergencyService>(),
      createSiren?.call() ?? LocalSosSiren(),
    ),
    child: const _SosContent(),
  );
}

class _SosContent extends StatefulWidget {
  const _SosContent();

  @override
  State<_SosContent> createState() => _SosContentState();
}

class _SosContentState extends State<_SosContent> with RouteAware {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    final emergency = context.read<EmergencyProvider>();
    _lifecycle = AppLifecycleListener(
      onHide: () => unawaited(emergency.stopSiren()),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null) voiceRouteObserver.subscribe(this, route);
  }

  @override
  void didPushNext() =>
      unawaited(context.read<EmergencyProvider>().stopSiren());

  @override
  void didPop() => unawaited(context.read<EmergencyProvider>().stopSiren());

  @override
  void dispose() {
    voiceRouteObserver.unsubscribe(this);
    _lifecycle.dispose();
    super.dispose();
  }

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
              const SizedBox(height: 8),
              Text(
                AppLocalizations.of(context)!.sosSirenNotice,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 13),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: emergencyRed),
                onPressed: emergency.busy || emergency.sirenActive
                    ? null
                    : emergency.simulate,
                icon: const Icon(Icons.sos),
                label: Text(AppLocalizations.of(context)!.runSos),
              ),
              if (emergency.sirenActive) ...[
                Semantics(
                  liveRegion: true,
                  child: Text(AppLocalizations.of(context)!.sosSirenPlaying),
                ),
                FilledButton.tonalIcon(
                  onPressed: emergency.stopSiren,
                  icon: const Icon(Icons.volume_off),
                  label: Text(AppLocalizations.of(context)!.sosSirenStop),
                ),
              ],
              if (emergency.sirenFailed)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    AppLocalizations.of(context)!.sosSirenUnavailable,
                  ),
                ),
              if (emergency.incident != null && !emergency.sirenActive)
                TextButton.icon(
                  onPressed: emergency.playSiren,
                  icon: const Icon(Icons.volume_up),
                  label: Text(AppLocalizations.of(context)!.sosSirenPlay),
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
