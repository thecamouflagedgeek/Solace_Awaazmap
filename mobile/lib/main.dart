import 'package:flutter/material.dart';

import 'app.dart';
import 'config/constants.dart';
import 'providers/app_provider.dart';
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
  runApp(
    AwaazMap(
      state: AppProvider(
        ApiService(),
        storage,
        locale: locale.firstOrNull ?? supportedLocales.first,
      ),
    ),
  );
}
