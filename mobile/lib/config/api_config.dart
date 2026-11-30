import 'package:flutter/foundation.dart';

abstract final class ApiConfig {
  static const _configuredBaseUrl = String.fromEnvironment('API_BASE_URL');
  static const _adbReverse = bool.fromEnvironment('ADB_REVERSE');
  static const _androidDevelopmentBaseUrl = 'http://192.168.11.6:8000';

  static String get baseUrl {
    if (kDebugMode && defaultTargetPlatform == TargetPlatform.android) {
      if (_adbReverse) {
        return _configuredBaseUrl.isEmpty
            ? 'http://127.0.0.1:8000'
            : _configuredBaseUrl;
      }
      if (_configuredBaseUrl.isEmpty) return _androidDevelopmentBaseUrl;
      final configured = Uri.tryParse(_configuredBaseUrl);
      if (configured != null &&
          const {'localhost', '127.0.0.1', '0.0.0.0'}.contains(
            configured.host,
          )) {
        // Loopback on a physical phone points back to the phone itself. Keep the
        // configured scheme and port, but address the development PC over Wi-Fi.
        return configured.replace(host: Uri.parse(_androidDevelopmentBaseUrl).host).toString();
      }
    }
    if (_configuredBaseUrl.isNotEmpty) return _configuredBaseUrl;
    // The Docker web build is served behind the same-origin nginx proxy. Using
    // the browser origin keeps localhost and LAN-device access working alike.
    if (kIsWeb) return Uri.base.origin;
    return 'http://127.0.0.1:8000';
  }

  static const apiPrefix = '/api';
}
