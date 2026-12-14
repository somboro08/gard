import 'dart:async';
import 'dart:io';

import '../net/api_client.dart';
import '../net/api_exception.dart';

/// Envoie au serveur les erreurs inattendues de l'appli (visibles dans la console d'administration,
/// onglet « Erreurs »). Discret : une même erreur n'est envoyée qu'une fois toutes les 10 minutes,
/// 20 envois au maximum par lancement, jamais d'échec visible, rien n'est envoyé hors-ligne.
/// Aucune donnée personnelle : message technique, trace, version de l'appli.
class ErrorUploader {
  ErrorUploader({
    required this.api,
    required this.appVersion,
    this.platform = 'android',
    this.maxPerSession = 20,
    this.cooldown = const Duration(minutes: 10),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final ApiClient api;
  final String appVersion;
  final String platform;
  final int maxPerSession;
  final Duration cooldown;
  final DateTime Function() _clock;

  final Map<String, DateTime> _lastSent = {};
  int _sent = 0;

  /// Erreurs normales (réseau coupé, refus du serveur) : pas un défaut de l'appli.
  static bool isExpected(Object error) =>
      error is ApiException || error is SocketException || error is TimeoutException || error is HandshakeException;

  void report(Object error, StackTrace? stack, String? where) {
    if (isExpected(error) || !api.isConfigured) return;
    final message = '$error';
    final key = '${where ?? ''}|${message.length > 200 ? message.substring(0, 200) : message}';
    final now = _clock();
    final last = _lastSent[key];
    if (last != null && now.difference(last) < cooldown) return;
    if (_sent >= maxPerSession) return;
    _lastSent[key] = now;
    _sent++;
    unawaited(_post(message, stack?.toString() ?? '', where ?? ''));
  }

  /// « Envoyer un rapport » depuis l'écran Aide : le journal récent, sans limite de fréquence.
  Future<bool> sendReport(String text) => _post(text, '', 'rapport utilisateur');

  Future<bool> _post(String message, String stack, String source) async {
    try {
      await api.post(
        '/app/errors',
        auth: false,
        timeout: const Duration(seconds: 15),
        body: {
          'message': message.length > 500 ? message.substring(0, 500) : message,
          'stack': stack.length > 4000 ? stack.substring(0, 4000) : stack,
          'source': source.length > 40 ? source.substring(0, 40) : source,
          'version': appVersion,
          'platform': platform,
        },
      );
      return true;
    } catch (_) {
      return false;
    }
  }
}
