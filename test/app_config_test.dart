import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unigest_app/core/config/app_config.dart';

/// Vérifie l'adresse du serveur selon le mode de lancement.
/// Lancer avec : flutter test test/app_config_test.dart [--dart-define=ENV=dev | --dart-define=API_URL=...]
void main() {
  const env = String.fromEnvironment('ENV', defaultValue: 'prod');
  const apiUrl = String.fromEnvironment('API_URL');

  test('baseUrl = serverUrl + /api et wsUrl = serverUrl + /ws', () {
    expect(AppConfig.baseUrl, '${AppConfig.serverUrl}/api');
    expect(AppConfig.wsUrl, '${AppConfig.serverUrl}/ws');
    expect(AppConfig.serverUrl.endsWith('/'), isFalse);
    expect(AppConfig.serverUrl.endsWith('/api'), isFalse);
  });

  test('adresse attendue pour le mode de lancement', () {
    if (apiUrl.isNotEmpty) {
      expect(AppConfig.serverUrl, apiUrl.endsWith('/') ? apiUrl.substring(0, apiUrl.length - 1) : apiUrl);
    } else if (env == 'dev') {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(AppConfig.serverUrl, 'http://10.0.2.2:5400');
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(AppConfig.serverUrl, 'http://localhost:5400');
      debugDefaultTargetPlatformOverride = null;
    } else {
      expect(AppConfig.serverUrl, 'https://api.lyuni-gest.com');
      expect(AppConfig.isDevelopment, isFalse);
    }
  });
}
