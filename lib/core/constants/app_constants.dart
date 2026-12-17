import '../config/app_config.dart';

/// Application-level constants
class AppConstants {
  /// Application name
  static const String appName = 'unigest_app';

  /// Racine du serveur (sans /api) : déléguée à [AppConfig], seule source de l'adresse.
  /// Utilisée par la couche enseignant (services/api_service.dart), dont les chemins
  /// commencent par /api.
  static String get baseUrl => AppConfig.serverUrl;


  static const String tokenKey = 'auth_token';
  static const String userKey = 'user_data';
  static const String themeKey = 'app_theme';

  static const String loginRoute = '/login';
  static const String homeRoute = '/home';
  static const String splashRoute = '/splash';

  static const String appelRoute = '/appel';
  static const String noteRoute = '/notes';
  static const String emploiRoute = '/emploi';
  static const String affectationsRoute = '/affectations';
  static const String seancesRoute = '/seances';
}
