import 'package:flutter/foundation.dart';

/// Configuration centralisée de l'application : SEULE source de l'adresse du serveur.
///
/// Le serveur visé se choisit au lancement, sans modifier le code :
///
///   flutter run                                    -> production (https://api.lyuni-gest.com)
///   flutter run --dart-define=ENV=dev              -> back local, port 5400
///        (émulateur Android : 10.0.2.2 ; simulateur iOS, web, bureau : localhost)
///   flutter run --dart-define=API_URL=http://192.168.1.20:5400
///        -> adresse explicite (téléphone physique sur le même Wi-Fi que le back)
///
/// API_URL est prioritaire sur ENV. L'adresse se donne SANS le suffixe /api.
class AppConfig {
  static const String _productionUrl = 'https://api.lyuni-gest.com';
  static const int _devApiPort = 5400;

  static const String _envDefine = String.fromEnvironment('ENV', defaultValue: 'prod');
  static const String _apiUrlDefine = String.fromEnvironment('API_URL');

  /// Environnement courant, déduit de --dart-define=ENV.
  static Environment get environment {
    final v = _envDefine.toLowerCase();
    return (v == 'dev' || v == 'development' || v == 'local')
        ? Environment.development
        : Environment.production;
  }

  static bool get isDevelopment => environment == Environment.development;

  /// Racine du serveur, sans /api (ex. https://api.lyuni-gest.com).
  static String get serverUrl {
    if (_apiUrlDefine.isNotEmpty) return _sansSlashFinal(_apiUrlDefine);
    switch (environment) {
      case Environment.development:
        return 'http://$_devApiHost:$_devApiPort';
      case Environment.production:
        return _productionUrl;
    }
  }

  /// Base des appels REST (ex. https://api.lyuni-gest.com/api).
  static String get baseUrl => '$serverUrl/api';

  /// Point d'entrée WebSocket / SockJS de la messagerie.
  static String get wsUrl => '$serverUrl/ws';

  /// Hôte du back local selon la plateforme.
  static String get _devApiHost {
    if (kIsWeb) return 'localhost';
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        // L'émulateur Android voit la machine hôte à l'adresse 10.0.2.2.
        // Pour un téléphone physique, utiliser --dart-define=API_URL=http://<IP du PC>:5400
        return '10.0.2.2';
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
      case TargetPlatform.linux:
      case TargetPlatform.windows:
      case TargetPlatform.fuchsia:
        return 'localhost';
    }
  }

  static String _sansSlashFinal(String url) =>
      url.endsWith('/') ? url.substring(0, url.length - 1) : url;

  // Timeouts
  static const Duration connectionTimeout = Duration(seconds: 30);
  static const Duration receiveTimeout = Duration(seconds: 30);
  static const Duration sendTimeout = Duration(seconds: 30);

  // Configuration JWT
  static const Duration tokenExpiration = Duration(hours: 24);
  static const Duration tokenRefreshThreshold = Duration(hours: 1);

  // Pagination
  static const int defaultPageSize = 20;

  // Cache
  static const Duration cacheDuration = Duration(hours: 1);
}

enum Environment {
  development,
  production,
}
