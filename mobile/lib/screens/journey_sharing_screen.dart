import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';

import 'package:provider/provider.dart';

import '../providers/app_provider.dart';

import '../widgets/design.dart';

class JourneySharingScreen extends StatelessWidget {
  const JourneySharingScreen({super.key});

  @override
  Widget build(BuildContext context) => DesignPage(
    title: AppLocalizations.of(context)!.journeysTab,
    bottom: const MainTabs(selected: 2),
    children: [
      Surface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconTile(Icons.share_outlined),
            SizedBox(height: 10),
            Text(
              AppLocalizations.of(context)!.liveSharing,
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 22),
            ),
            Text(AppLocalizations.of(context)!.liveUnavailable),
          ],
        ),
      ),
      Surface(
        child: Text(
          context.read<AppProvider>().journeySharingConsent
              ? AppLocalizations.of(context)!.demoConsentYes
              : AppLocalizations.of(context)!.demoConsentNo,
        ),
      ),
      FeatureLink(
        Icons.map_outlined,
        AppLocalizations.of(context)!.planJourney,
        '/destination',
      ),
    ],
  );
}
