import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'config/app_routes.dart';
import 'config/app_theme.dart';
import 'config/constants.dart';
import 'l10n/app_localizations.dart';
import 'providers/app_provider.dart';
import 'providers/voice_provider.dart';
import 'services/emergency_service.dart';

class AwaazMap extends StatelessWidget {
  const AwaazMap({super.key, required this.state, this.checkBackend = true});
  final AppProvider state;
  final bool checkBackend;

  @override
  Widget build(BuildContext context) => MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: state),
      ChangeNotifierProvider(create: (_) => VoiceProvider()),
      Provider(create: (_) => EmergencyService(state.api)),
    ],
    child: Consumer<AppProvider>(
      builder: (context, state, child) => MaterialApp(
        title: 'AwaazMap',
        theme: appTheme,
        locale: state.locale,
        supportedLocales: supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        routes: appRoutes(checkBackend: checkBackend),
      ),
    ),
  );
}
