import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';

import '../config/app_theme.dart';
import '../widgets/design.dart';
import 'navigation_screen.dart';

class RoutePreviewOptions {
  const RoutePreviewOptions(
    this.destination,
    this.transit,
    this.stepFree,
    this.avoidSteep,
  );
  final String destination;
  final bool transit;
  final bool stepFree;
  final bool avoidSteep;
}

class RoutePreviewScreen extends StatelessWidget {
  const RoutePreviewScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final args = ModalRoute.of(context)?.settings.arguments;
    final options = args is RoutePreviewOptions ? args : null;
    return DesignPage(
      title: AppLocalizations.of(context)!.routePreview,
      children: [
        const ClipRRect(
          borderRadius: BorderRadius.all(Radius.circular(25)),
          child: SizedBox(height: 180, child: SampleMap()),
        ),
        Surface(
          color: honey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                AppLocalizations.of(context)!.illustrativeRoute,
                style: TextStyle(fontWeight: FontWeight.w900),
              ),
              Text(
                options?.destination.isNotEmpty == true
                    ? options!.destination
                    : AppLocalizations.of(context)!.sampleDestination,
              ),
              Text(
                AppLocalizations.of(context)!.routeDemoStats,
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 28),
              ),
              if (options != null)
                Text(
                  [
                    options.transit
                        ? AppLocalizations.of(context)!.transit
                        : AppLocalizations.of(context)!.walking,
                    if (options.stepFree)
                      AppLocalizations.of(context)!.stepFreeShort,
                    if (options.avoidSteep)
                      AppLocalizations.of(context)!.avoidSlopes,
                  ].join(' · '),
                ),
            ],
          ),
        ),
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                AppLocalizations.of(context)!.accessUnknown,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              SizedBox(height: 8),
              Text(AppLocalizations.of(context)!.verifyRoute),
            ],
          ),
        ),
        FilledButton(
          onPressed: () => Navigator.pushNamed(context, '/navigation'),
          child: Text(AppLocalizations.of(context)!.previewNavigation),
        ),
      ],
    );
  }
}
