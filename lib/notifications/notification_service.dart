import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../core/error_reporter.dart';
import 'reminders.dart';

/// Notifications affichées par le téléphone lui-même : confirmations immédiates et rappels
/// programmés (ils fonctionnent sans Internet et même application fermée).
class NotificationService {
  NotificationService([FlutterLocalNotificationsPlugin? plugin])
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  static const channelId = 'garde_events';
  static const _channelName = 'Activité du centre';
  static const _smallIcon = 'ic_stat_garde';

  final FlutterLocalNotificationsPlugin _plugin;
  bool _ready = false;

  /// Ouvre la fiche d'un véhicule (branché par l'appli une fois la navigation prête).
  void Function(String vehicleId)? _handler;
  String? _pendingVehicleId;

  bool get ready => _ready;

  Future<void> init() async {
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(android: AndroidInitializationSettings(_smallIcon)),
        onDidReceiveNotificationResponse: (r) => openVehicle(r.payload),
      );
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await android?.createNotificationChannel(const AndroidNotificationChannel(
        channelId,
        _channelName,
        description: 'Dépôts, remises, rappels de fin de garde et alertes de sécurité.',
        importance: Importance.high,
      ));
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) {
        openVehicle(launch?.notificationResponse?.payload);
      }
      _ready = true;
    } catch (e, st) {
      ErrorReporter.report(e, st, where: 'notifications');
    }
  }

  /// Demande l'autorisation d'afficher des notifications (Android 13+). Vrai si accordée.
  Future<bool> requestPermission() async {
    if (!_ready) return false;
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      return await android?.requestNotificationsPermission() ?? true;
    } catch (e, st) {
      ErrorReporter.report(e, st, where: 'autorisation notifications');
      return false;
    }
  }

  /// Branche la navigation : un clic reçu avant (démarrage à froid) est rejoué aussitôt.
  void attach(void Function(String vehicleId) handler) {
    _handler = handler;
    final pending = _pendingVehicleId;
    if (pending != null) {
      _pendingVehicleId = null;
      handler(pending);
    }
  }

  void detach() => _handler = null;

  /// Clic sur une notification (ou message reçu) : [vehicleId] vide = rien à ouvrir.
  void openVehicle(String? vehicleId) {
    if (vehicleId == null || vehicleId.isEmpty) return;
    final h = _handler;
    if (h == null) {
      _pendingVehicleId = vehicleId;
    } else {
      h(vehicleId);
    }
  }

  NotificationDetails get _details => const NotificationDetails(
        android: AndroidNotificationDetails(
          channelId,
          _channelName,
          importance: Importance.high,
          priority: Priority.high,
          icon: _smallIcon,
        ),
      );

  static int _freshId() => (DateTime.now().microsecondsSinceEpoch ~/ 1000) & 0x7fffffff;

  Future<void> show({required String title, required String body, String? vehicleId}) async {
    if (!_ready) return;
    try {
      await _plugin.show(
        id: _freshId(),
        title: title,
        body: body,
        notificationDetails: _details,
        payload: vehicleId,
      );
    } catch (e, st) {
      ErrorReporter.report(e, st, where: 'notification');
    }
  }

  /// Aligne les rappels programmés sur [wanted] : retire ceux qui n'ont plus lieu d'être
  /// (véhicule remis, supprimé…), programme les autres. Les notifications déjà affichées restent.
  Future<void> reconcile(List<Reminder> wanted) async {
    if (!_ready) return;
    try {
      final keep = {for (final r in wanted) r.id};
      for (final p in await _plugin.pendingNotificationRequests()) {
        if (!keep.contains(p.id)) await _plugin.cancel(id: p.id);
      }
      for (final r in wanted) {
        await _plugin.zonedSchedule(
          id: r.id,
          title: r.title,
          body: r.body,
          scheduledDate: tz.TZDateTime.fromMillisecondsSinceEpoch(tz.UTC, r.at.millisecondsSinceEpoch),
          notificationDetails: _details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: r.vehicleId,
        );
      }
    } catch (e, st) {
      ErrorReporter.report(e, st, where: 'rappels');
    }
  }

  Future<void> cancelReminders() => reconcile(const []);

  @visibleForTesting
  void debugSetReady(bool v) => _ready = v;
}
