/// Configuration publiée par le serveur (console d'administration) : annonces, maintenance,
/// mise à jour obligatoire, inscriptions. Pur Dart : testable sans réseau.
library;

enum AnnouncementStyle { card, modal, sheet }

enum AnnouncementLevel { info, success, warning, critical }

class Announcement {
  const Announcement({
    required this.id,
    required this.title,
    required this.body,
    this.style = AnnouncementStyle.card,
    this.level = AnnouncementLevel.info,
    this.accountsOnly = false,
    this.dismissible = true,
    this.actionLabel = '',
    this.actionUrl = '',
    this.revision = 1,
    this.endsAt,
  });

  final String id;
  final String title;
  final String body;
  final AnnouncementStyle style;
  final AnnouncementLevel level;
  final bool accountsOnly;
  final bool dismissible;
  final String actionLabel;
  final String actionUrl;
  final int revision;
  final DateTime? endsAt;

  /// Identifie « cette annonce dans cet état » : modifier l'annonce côté serveur la réaffiche.
  String get key => '$id:$revision';

  bool get hasAction => actionLabel.isNotEmpty && Uri.tryParse(actionUrl)?.scheme == 'https';

  /// null si l'entrée est inutilisable (on l'ignore plutôt que de planter).
  static Announcement? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'];
    final title = j['title'];
    final body = j['body'];
    if (id is! String || title is! String || body is! String || id.isEmpty) return null;
    return Announcement(
      id: id,
      title: title,
      body: body,
      style: _enum(AnnouncementStyle.values, j['style'], AnnouncementStyle.card),
      level: _enum(AnnouncementLevel.values, j['level'], AnnouncementLevel.info),
      accountsOnly: j['audience'] == 'accounts',
      dismissible: j['dismissible'] != false,
      actionLabel: j['actionLabel'] is String ? j['actionLabel'] as String : '',
      actionUrl: j['actionUrl'] is String ? j['actionUrl'] as String : '',
      revision: j['revision'] is int ? j['revision'] as int : 1,
      endsAt: j['endsAt'] is String ? DateTime.tryParse(j['endsAt'] as String) : null,
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'title': title,
        'body': body,
        'style': style.name,
        'level': level.name,
        'audience': accountsOnly ? 'accounts' : 'all',
        'dismissible': dismissible,
        'actionLabel': actionLabel,
        'actionUrl': actionUrl,
        'revision': revision,
        'endsAt': endsAt?.toUtc().toIso8601String(),
      };
}

T _enum<T extends Enum>(List<T> values, Object? name, T fallback) {
  for (final v in values) {
    if (v.name == name) return v;
  }
  return fallback;
}

/// Compare deux versions « 1.2.3 » (les parties manquantes valent 0). <0 si a est plus ancienne.
int compareVersions(String a, String b) {
  List<int> parts(String v) => [
        for (final p in v.trim().split('.')) int.tryParse(p) ?? 0,
      ];
  final x = parts(a);
  final y = parts(b);
  for (var i = 0; i < 3; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d < 0 ? -1 : 1;
  }
  return 0;
}

class RemoteConfig {
  const RemoteConfig({
    this.maintenance = false,
    this.maintenanceMessage = '',
    this.minVersion = '',
    this.latestVersion = '',
    this.updateUrl = '',
    this.signupsEnabled = true,
    this.supportPhone = '',
    this.supportEmail = '',
    this.announcements = const [],
  });

  static const empty = RemoteConfig();

  final bool maintenance;
  final String maintenanceMessage;
  final String minVersion;
  final String latestVersion;
  final String updateUrl;
  final bool signupsEnabled;

  /// Contact du support (WhatsApp / appel, e-mail) : renseigné depuis la console d'administration.
  final String supportPhone;
  final String supportEmail;
  final List<Announcement> announcements;

  factory RemoteConfig.fromJson(Object? json) {
    if (json is! Map) return empty;
    final m = json['maintenance'];
    final list = json['announcements'];
    return RemoteConfig(
      maintenance: m is Map && m['on'] == true,
      maintenanceMessage: m is Map && m['message'] is String ? m['message'] as String : '',
      minVersion: json['minVersion'] is String ? json['minVersion'] as String : '',
      latestVersion: json['latestVersion'] is String ? json['latestVersion'] as String : '',
      updateUrl: json['updateUrl'] is String ? json['updateUrl'] as String : '',
      signupsEnabled: json['signupsEnabled'] != false,
      supportPhone: json['supportPhone'] is String ? json['supportPhone'] as String : '',
      supportEmail: json['supportEmail'] is String ? json['supportEmail'] as String : '',
      announcements: list is List ? list.map(Announcement.fromJson).whereType<Announcement>().toList() : const [],
    );
  }

  Map<String, Object?> toJson() => {
        'maintenance': {'on': maintenance, 'message': maintenanceMessage},
        'minVersion': minVersion,
        'latestVersion': latestVersion,
        'updateUrl': updateUrl,
        'signupsEnabled': signupsEnabled,
        'supportPhone': supportPhone,
        'supportEmail': supportEmail,
        'announcements': [for (final a in announcements) a.toJson()],
      };

  /// Cette copie de l'appli est-elle trop ancienne pour continuer ?
  bool updateRequired(String appVersion) => minVersion.isNotEmpty && compareVersions(appVersion, minVersion) < 0;

  /// Une version plus récente existe (sans obligation).
  bool updateAvailable(String appVersion) =>
      !updateRequired(appVersion) && latestVersion.isNotEmpty && compareVersions(appVersion, latestVersion) < 0;

  /// Sans le drapeau de maintenance : une maintenance mémorisée ne doit pas rester affichée hors-ligne.
  RemoteConfig withoutMaintenance() => RemoteConfig(
        minVersion: minVersion,
        latestVersion: latestVersion,
        updateUrl: updateUrl,
        signupsEnabled: signupsEnabled,
        supportPhone: supportPhone,
        supportEmail: supportEmail,
        announcements: announcements,
      );
}
