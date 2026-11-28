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
}
