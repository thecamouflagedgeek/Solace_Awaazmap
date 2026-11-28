import 'dart:async';

import 'package:flutter/material.dart';

import 'app.dart';
import 'config/constants.dart';
import 'providers/app_provider.dart';
import 'providers/auth_provider.dart';
import 'services/auth_service.dart';
import 'widgets/account_forms.dart';
import 'services/api_service.dart';
import 'services/storage_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const storage = StorageService();
  String? language;
  try {
    language = await storage.readLanguage();
  } on Exception {
    // Run with the default locale when platform storage is unavailable.
  }
  final locale = supportedLocales.where(
    (locale) => locale.languageCode == language,
  );
  final state = AppProvider(
    ApiService(),
    storage,
    locale: locale.firstOrNull ?? supportedLocales.first,
  );
  late final AuthProvider auth;
  auth = AuthProvider(
    AuthService(ApiService(accessToken: () async => auth.token)),
    storage,
  );
  runApp(AwaazMap(state: state, auth: auth));
  unawaited(
    auth.restore().then((_) async {
      final language = auth.user?.language;
      if (language != null) await applyAccountLanguage(state, language);
    }),
  );
}
