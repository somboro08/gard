/// Réglages fixés à la COMPILATION (variables d'environnement), jamais dans le code :
///
///   flutter build apk --release \
///     --dart-define=API_URL=https://garde-api.onrender.com \
///     --dart-define=FIREBASE_API_KEY=… --dart-define=FIREBASE_APP_ID=… \
///     --dart-define=FIREBASE_PROJECT_ID=… --dart-define=FIREBASE_SENDER_ID=…
///
/// ou, en local, depuis un fichier :  flutter run --dart-define-from-file=env.json
/// (modèle : env.example.json). Le CI les lit dans les « Variables » du dépôt GitHub.
/// Changer d'hébergeur = changer la variable API_URL et recompiler, sans toucher au code.
abstract final class AppEnv {
  /// Adresse du serveur (ex. https://garde-api.onrender.com). Vide = application 100 % locale.
  static const String apiUrl = String.fromEnvironment('API_URL');

  static const String firebaseApiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const String firebaseAppId = String.fromEnvironment('FIREBASE_APP_ID');
  static const String firebaseProjectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const String firebaseSenderId = String.fromEnvironment('FIREBASE_SENDER_ID');

  /// Les notifications à distance ne sont actives que si Firebase est entièrement configuré.
  static bool get pushConfigured =>
      firebaseApiKey.isNotEmpty &&
      firebaseAppId.isNotEmpty &&
      firebaseProjectId.isNotEmpty &&
      firebaseSenderId.isNotEmpty;
}
