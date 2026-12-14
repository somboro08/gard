import 'dart:async';

import 'core/app_info.dart';
import 'core/error_reporter.dart';
import 'data/sqlite_repository.dart';
import 'data/sqlite_sync_store.dart';
import 'net/api_client.dart';
import 'net/api_config.dart';
import 'net/token_store.dart';
import 'notifications/notification_service.dart';
import 'notifications/push_service.dart';
import 'remote/error_uploader.dart';
import 'remote/remote_config_service.dart';
import 'security/local_auth_lock.dart';
import 'security/pickup_crypto.dart';
import 'security/pin_store.dart';
import 'security/secure_secret_store.dart';
import 'state/app_controller.dart';
import 'sync/audit_service.dart';
import 'sync/client_service.dart';
import 'sync/connectivity.dart';
import 'sync/session.dart';
import 'sync/sync_service.dart';
import 'sync/team_service.dart';

/// Assemble l'application : base locale, cache, compte, réseau, synchronisation.
///
/// L'appli démarre TOUJOURS depuis la base locale. Si la couche réseau échoue à s'initialiser
/// (plugin indisponible…), elle reste utilisable en mode local au lieu de planter.
Future<AppController> createAppController() async {
  final repo = SqliteParkingRepository();
  final secrets = SecureSecretStore();
  final controller = AppController(repo)
    ..vault = ClientVault(secrets)
    ..presence = UserPresence(lock: LocalAuthLock(), pin: PinStore(secrets));
  await controller.init(); // ouvre SQLite (migrations comprises)

  // Notifications locales (confirmations, rappels) : indépendantes du réseau.
  final notifications = NotificationService();
  controller.notifications = notifications;
  try {
    await notifications.init();
    if (controller.notificationsEnabled) await notifications.requestPermission();
  } catch (e, st) {
    ErrorReporter.report(e, st, where: 'notifications');
  }

  try {
    final store = SqliteSyncStore(repo);
    final config = ApiConfig(await repo.getSetting('api_url'));
    final tokens = SecureTokenStore();
    final api = ApiClient(baseUrl: () => config.url, tokens: tokens);
    final net = ConnectivityService(probe: PluginNetworkProbe(), ping: api.ping);
    final sync = SyncService(
      store: store,
      api: api,
      connectivity: net,
      onChanged: (change) => unawaited(controller.onSyncChange(change)),
    );
    final session = SessionController(
      api: api,
      tokens: tokens,
      settings: repo,
      store: store,
      onLocalDataReset: controller.onLocalDataReset,
    )..sync = sync;

    controller
      ..sync = sync
      ..syncStore = store
      ..session = session
      ..team = TeamService(api)
      ..audit = AuditService(api)
      ..client = ClientService(api)
      ..apiConfig = config;

    // Notifications venant des autres téléphones (facultatif : demande la configuration Firebase).
    final push = PushService(
      notifications: notifications,
      api: api,
      client: controller.client!,
      vault: controller.vault,
    );
    controller.push = push;
    session.onBeforeLogout = push.unregisterAccount;
    session.addListener(() {
      if (session.signedIn && !session.expired) unawaited(push.syncRegistrations(signedIn: true));
    });

    final remote = RemoteConfigService(
      api: api,
      read: repo.getSetting,
      write: repo.setSetting,
      appVersion: appVersion,
    );
    controller.remote = remote;
    final uploader = ErrorUploader(api: api, appVersion: appVersion);
    controller.errorUploader = uploader;
    ErrorReporter.sink = uploader.report;
    await remote.init();

    await session.init();
    await controller.loadRoles();
    await net.start();
    await sync.start();
    unawaited(api.wake());
    unawaited(push.init().then((_) => push.syncRegistrations(signedIn: session.signedIn && !session.expired)));
  } catch (e, st) {
    ErrorReporter.report(e, st, where: 'démarrage synchro');
  }
  unawaited(controller.refreshReminders());
  return controller;
}
