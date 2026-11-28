import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../models/voice_intent.dart';

import '../widgets/design.dart';

class TransportScreen extends StatelessWidget {
  const TransportScreen({super.key});

  @override
  Widget build(BuildContext context) => DesignPage(
    title: AppLocalizations.of(context)!.publicTransport,
    children: [
      ClipRRect(
        borderRadius: BorderRadius.all(Radius.circular(23)),
        child: SizedBox(height: 144, child: ReferencePhoto(Photos.train)),
      ),
      Surface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              AppLocalizations.of(context)!.stationBoarding,
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
            ),
            SizedBox(height: 7),
            if (ModalRoute.of(context)?.settings.arguments case VoiceIntent(
              accessibilityFeature: 'lift',
            ))
              Text(AppLocalizations.of(context)!.voiceLiftQuery),
            Text(AppLocalizations.of(context)!.transitUnavailable),
          ],
        ),
      ),
      FeatureLink(
        Icons.directions_transit_outlined,
        AppLocalizations.of(context)!.planTransit,
        '/destination',
      ),
    ],
  );
}
