import 'package:flutter_test/flutter_test.dart';
import 'package:garde/remote/remote_config.dart';

void main() {
  test('compareVersions', () {
    expect(compareVersions('1.0.0', '1.0.1'), -1);
    expect(compareVersions('1.2', '1.2.0'), 0);
    expect(compareVersions('2.0.0', '1.9.9'), 1);
    expect(compareVersions('1.10.0', '1.9.0'), 1);
  });

  test('analyse la réponse du serveur et ignore les annonces invalides', () {
    final c = RemoteConfig.fromJson({
      'maintenance': {'on': true, 'message': 'Retour à 18 h'},
      'minVersion': '1.1.0',
      'latestVersion': '1.2.0',
      'updateUrl': 'https://exemple.bj/garde.apk',
      'signupsEnabled': false,
      'announcements': [
        {'id': 'a', 'title': 'T', 'body': 'B', 'style': 'modal', 'level': 'critical', 'audience': 'accounts', 'revision': 3},
        {'title': 'sans id'},
        'n\'importe quoi',
      ],
    });
    expect(c.maintenance, isTrue);
    expect(c.signupsEnabled, isFalse);
    expect(c.announcements, hasLength(1));
    final a = c.announcements.single;
    expect(a.style, AnnouncementStyle.modal);
    expect(a.level, AnnouncementLevel.critical);
    expect(a.accountsOnly, isTrue);
    expect(a.key, 'a:3');
    expect(c.updateRequired('1.0.0'), isTrue);
    expect(c.updateRequired('1.1.0'), isFalse);
    expect(c.updateAvailable('1.1.0'), isTrue);
    expect(c.updateAvailable('1.0.0'), isFalse);
  });

  test('configuration absente ou illisible = valeurs neutres', () {
    final c = RemoteConfig.fromJson('bizarre');
    expect(c.maintenance, isFalse);
    expect(c.signupsEnabled, isTrue);
    expect(c.updateRequired('0.0.1'), isFalse);
  });

  test('aller-retour JSON et maintenance non mémorisée', () {
    final c = RemoteConfig.fromJson({
      'maintenance': {'on': true, 'message': 'x'},
      'announcements': [
        {'id': 'z', 'title': 'T', 'body': 'B'},
      ],
    });
    final back = RemoteConfig.fromJson(c.toJson());
    expect(back.maintenance, isTrue);
    expect(back.announcements.single.id, 'z');
    expect(back.withoutMaintenance().maintenance, isFalse);
  });

  test('lien d\'action : https seulement', () {
    const ok = Announcement(id: 'a', title: 't', body: 'b', actionLabel: 'Go', actionUrl: 'https://x.bj');
    const bad = Announcement(id: 'a', title: 't', body: 'b', actionLabel: 'Go', actionUrl: 'http://x.bj');
    expect(ok.hasAction, isTrue);
    expect(bad.hasAction, isFalse);
  });
}
