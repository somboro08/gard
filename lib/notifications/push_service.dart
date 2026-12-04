import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import '../core/app_env.dart';
import '../core/error_reporter.dart';
import '../net/api_client.dart';
import '../net/api_exception.dart';
import '../security/pickup_crypto.dart';
import '../sync/client_service.dart';
import 'notification_service.dart';

/// Notifications venues du serveur (téléphones des autres agents, du propriétaire, du client) :
/// Firebase Cloud Messaging. Entièrement facultatif : sans configuration (variables FIREBASE_*),
/// ce service ne fait rien et l'appli reste pleinement utilisable avec ses rappels locaux.
class PushService {
  PushService({
    required this.notifications,
    required this.api,
    required this.client,
    this.vault,
  });

  final NotificationService notifications;
  final ApiClient api;
  final ClientService client;
  final ClientVault? vault;

  String? _token;
  bool _started = false;
  bool _accountRegistered = false;

  /// Vrai quand Firebase est configuré et initialisé.
  bool get active => _started && _token != null;

  Future<void> init() async {
    if (!AppEnv.pushConfigured) return;
    try {
      await Firebase.initializeApp(
        options: const FirebaseOptions(
          apiKey: AppEnv.firebaseApiKey,
          appId: AppEnv.firebaseAppId,
          messagingSenderId: AppEnv.firebaseSenderId,
          projectId: AppEnv.firebaseProjectId,
        ),
      );
      final fcm = FirebaseMessaging.instance;
      _token = await fcm.getToken();
      _started = true;

      fcm.onTokenRefresh.listen((t) {
        _token = t;
        _accountRegistered = false;
        unawaited(syncRegistrations());
      });
      // Application ouverte : Android n'affiche pas lui-même le message, on le montre.
      FirebaseMessaging.onMessage.listen((m) {
        final n = m.notification;
        if (n == null) return;
        unawaited(notifications.show(
          title: n.title ?? 'Garde',
          body: n.body ?? '',
          vehicleId: m.data['vehicleId'] as String?,
        ));
      });
      FirebaseMessaging.onMessageOpenedApp.listen((m) => notifications.openVehicle(m.data['vehicleId'] as String?));
      final first = await fcm.getInitialMessage();
      if (first != null) notifications.openVehicle(first.data['vehicleId'] as String?);
    } catch (e, st) {
      ErrorReporter.report(e, st, where: 'notifications à distance');
    }
  }

  /// Enregistre cet appareil pour le compte connecté ET abonne les véhicules sécurisés
  /// de ce téléphone. Sans danger à répéter (le serveur ignore les doublons).
  Future<void> syncRegistrations({bool signedIn = false}) async {
    final token = _token;
    if (!active || token == null || !api.isConfigured) return;
    try {
      if (signedIn && !_accountRegistered) {
        await api.post('/devices', body: {'token': token, 'platform': 'android'});
        _accountRegistered = true;
      }
    } on ApiException catch (e) {
      if (!e.isRetryable) ErrorReporter.report(e, null, where: 'enregistrement appareil');
    } catch (e, st) {
      ErrorReporter.report(e, st, where: 'enregistrement appareil');
    }
    await subscribeTickets();
  }

  /// Abonne ce téléphone aux notifications de chacun de ses véhicules sécurisés.
  Future<void> subscribeTickets() async {
    final token = _token;
    final v = vault;
    if (!active || token == null || v == null) return;
    try {
      for (final t in await v.tickets()) {
        final sig = await v.signPush(t.vehicleId, token);
        if (sig != null) await client.subscribe(t.vehicleId, token: token, sig: sig);
      }
    } catch (e, st) {
      ErrorReporter.report(e, st, where: 'abonnement véhicule');
    }
  }

  /// À la déconnexion : le téléphone ne reçoit plus les notifications de ce compte.
  Future<void> unregisterAccount() async {
    final token = _token;
    _accountRegistered = false;
    if (!active || token == null || !api.isConfigured) return;
    try {
      await api.post('/devices/unregister', body: {'token': token});
    } catch (_) {
      // Hors-ligne : le serveur retirera de lui-même un jeton devenu invalide.
    }
  }
}
