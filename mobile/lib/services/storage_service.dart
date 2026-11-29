import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class StorageService {
  const StorageService([this.storage = const FlutterSecureStorage()]);
  final FlutterSecureStorage storage;

  Future<String?> readLanguage() => storage.read(key: 'language');
  Future<void> saveLanguage(String language) =>
      storage.write(key: 'language', value: language);

  Future<String?> readToken() => storage.read(key: 'auth_access_token');
  Future<void> saveToken(String token) =>
      storage.write(key: 'auth_access_token', value: token);
  Future<void> clearToken() => storage.delete(key: 'auth_access_token');

  Future<bool> readVoiceConsent(int accountId) async =>
      await storage.read(key: 'voice_consent_v1_$accountId') == 'true';

  Future<void> saveVoiceConsent(int accountId, bool enabled) => storage.write(
    key: 'voice_consent_v1_$accountId',
    value: enabled.toString(),
  );

  Future<bool> readVoiceInteractionSounds() async =>
      await storage.read(key: 'voice_interaction_sounds') != 'false';

  Future<void> saveVoiceInteractionSounds(bool enabled) =>
      storage.write(key: 'voice_interaction_sounds', value: enabled.toString());
}
