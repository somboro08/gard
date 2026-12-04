import '../core/app_env.dart';

/// Adresse du serveur. Fixée à la compilation par la variable d'environnement API_URL
/// (voir [AppEnv]) ; le « mode technique » de l'appli peut la remplacer sur un appareil (tests).
class ApiConfig {
  ApiConfig([String? override]) : url = (override == null || override.isEmpty) ? defaultUrl : override;

  static final String defaultUrl = normalize(AppEnv.apiUrl);

  String url;

  /// Nettoie une saisie : espaces, « / » final, schéma ajouté si absent (https par défaut).
  static String normalize(String raw) {
    var s = raw.trim().replaceAll(RegExp(r'/+$'), '');
    if (s.isEmpty) return '';
    if (!RegExp(r'^https?://', caseSensitive: false).hasMatch(s)) s = 'https://$s';
    return s;
  }
}
