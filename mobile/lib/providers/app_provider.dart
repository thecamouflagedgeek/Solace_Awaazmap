import 'package:flutter/material.dart';

import '../config/constants.dart';
import '../services/api_service.dart';
import '../services/storage_service.dart';

enum ConnectionStatus { checking, connected, unavailable }

class AppProvider extends ChangeNotifier {
  AppProvider(this.api, this.storage, {this.locale = const Locale('en', 'IN')});

  final ApiService api;
  final StorageService storage;
  Locale locale;
  bool preferStepFree = false;
  bool journeySharingConsent = false;
  ConnectionStatus connection = ConnectionStatus.checking;

  /// Whether notification sounds play during voice interactions.
  /// Defaults to true; enabled by default for users who select visual assistance.
  bool voiceInteractionSounds = true;

  Future<void> loadPreferences() async {
    try {
      voiceInteractionSounds = await storage.readVoiceInteractionSounds();
    } on Exception {
      voiceInteractionSounds = true;
    }
    notifyListeners();
  }

  Future<void> setVoiceInteractionSounds(bool enabled) async {
    voiceInteractionSounds = enabled;
    notifyListeners();
    try {
      await storage.saveVoiceInteractionSounds(enabled);
    } on Exception {
      // Best-effort persistence; in-memory value is already updated.
    }
  }

  Future<void> setLanguage(String code) async {
    locale = supportedLocales.firstWhere(
      (locale) => locale.languageCode == code,
    );
    notifyListeners();
    await storage.saveLanguage(code);
  }

  Future<void> checkBackend() async {
    connection = ConnectionStatus.checking;
    notifyListeners();
    try {
      connection = await api.healthy()
          ? ConnectionStatus.connected
          : ConnectionStatus.unavailable;
    } on ApiException {
      connection = ConnectionStatus.unavailable;
    }
    notifyListeners();
  }
}
