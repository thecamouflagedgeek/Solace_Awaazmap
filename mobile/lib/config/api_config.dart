import 'package:flutter/foundation.dart';

abstract final class ApiConfig {
  static const _configuredBaseUrl = String.fromEnvironment('API_BASE_URL');

  static String get baseUrl {
    if (_configuredBaseUrl.isNotEmpty) return _configuredBaseUrl;
    if (kIsWeb) return 'http://127.0.0.1:8000';
    if (kDebugMode && defaultTargetPlatform == TargetPlatform.android) {
      // The current development machine's Wi-Fi address; override with
      // --dart-define=API_BASE_URL=... if the network assigns a new address.
      return 'http://192.168.11.6:8000';
    }
    return 'http://127.0.0.1:8000';
  }

  static const apiPrefix = '/api';
}
