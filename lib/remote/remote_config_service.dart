import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../net/api_client.dart';
import '../net/api_exception.dart';
import 'remote_config.dart';

/// Récupère la configuration publiée par le serveur : au démarrage, au retour au premier plan,
/// puis toutes les quelques minutes. La dernière version reçue est mémorisée : elle reste
/// valable hors-ligne (mise à jour obligatoire, annonces).
class RemoteConfigService extends ChangeNotifier {
  RemoteConfigService({
    required this.api,
    required this.read,
    required this.write,
    required this.appVersion,
    this.platform = 'android',
    this.interval = const Duration(minutes: 15),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final ApiClient api;
  final Future<String?> Function(String key) read;
  final Future<void> Function(String key, String value) write;
  final String appVersion;
  final String platform;
  final Duration interval;
  final DateTime Function() _clock;

  static const _configKey = 'remote_config';
  static const _dismissedKey = 'dismissed_announcements';

  RemoteConfig _config = RemoteConfig.empty;
  final List<String> _dismissed = [];
  Timer? _timer;
  bool _disposed = false;

  RemoteConfig get config => _config;

  bool get updateRequired => _config.updateRequired(appVersion);
  bool get updateAvailable => _config.updateAvailable(appVersion);
  bool get maintenance => _config.maintenance;
  bool get signupsEnabled => _config.signupsEnabled;

  Future<void> init() async {
    try {
      final raw = await read(_configKey);
      if (raw != null) _config = RemoteConfig.fromJson(jsonDecode(raw)).withoutMaintenance();
      final d = await read(_dismissedKey);
      if (d != null && jsonDecode(d) is List) {
        _dismissed.addAll([for (final e in jsonDecode(d) as List) e.toString()]);
      }
    } catch (_) {
      // Mémoire locale illisible : on repart d'une configuration vide.
    }
    if (!_disposed) notifyListeners();
    _timer = Timer.periodic(interval, (_) => unawaited(refresh()));
    unawaited(refresh());
  }

  /// Interroge le serveur. Sans réseau ou en cas d'erreur : on garde la configuration connue.
  Future<void> refresh() async {
    if (!api.isConfigured || _disposed) return;
    try {
      final json = await api.get(
        '/app/config',
        auth: false,
        query: {'version': appVersion, 'platform': platform},
      );
      if (json is! Map) return;
      _config = RemoteConfig.fromJson(json);
      await write(_configKey, jsonEncode(_config.toJson()));
      if (!_disposed) notifyListeners();
    } on ApiException {
      // Hors-ligne, serveur qui dort : on réessaiera.
    } catch (_) {
      // Réponse inattendue : ignorée.
    }
  }

  bool isDismissed(Announcement a) => _dismissed.contains(a.key);

  /// Annonces à montrer maintenant pour ce style : ni fermées, ni expirées, ni réservées aux comptes.
  List<Announcement> visible(AnnouncementStyle style, {required bool signedIn}) {
    final now = _clock();
    return [
      for (final a in _config.announcements)
        if (a.style == style &&
            (signedIn || !a.accountsOnly) &&
            !isDismissed(a) &&
            (a.endsAt == null || a.endsAt!.isAfter(now)))
          a,
    ];
  }

  Future<void> dismiss(Announcement a) => dismissKey(a.key);

  Future<void> dismissKey(String key) async {
    if (_dismissed.contains(key)) return;
    _dismissed.add(key);
    if (_dismissed.length > 100) _dismissed.removeRange(0, _dismissed.length - 100);
    if (!_disposed) notifyListeners();
    try {
      await write(_dismissedKey, jsonEncode(_dismissed));
    } catch (_) {}
  }

  /// Clé de fermeture de l'invitation « une nouvelle version existe ».
  String get updateKey => 'update:${_config.latestVersion}';

  bool get updateHintVisible => updateAvailable && !_dismissed.contains(updateKey);

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
