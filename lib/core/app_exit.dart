import 'package:flutter/services.dart';

/// Quitter l'écran sans fermer l'application.
///
/// Sous Android, « Retour » depuis l'écran principal ferme l'activité : l'appli repart de zéro
/// au prochain lancement et la saisie en cours est perdue. On la met plutôt en arrière-plan
/// (comme WhatsApp) : elle revient exactement où elle était.
abstract final class AppExit {
  static const _channel = MethodChannel('garde/app');

  static Future<void> moveToBackground() async {
    try {
      final ok = await _channel.invokeMethod<bool>('moveToBackground');
      if (ok == true) return;
    } on MissingPluginException {
      // Pas de code natif (iOS, tests) : comportement standard ci-dessous.
    } on PlatformException {
      // idem
    }
    await SystemNavigator.pop();
  }
}
