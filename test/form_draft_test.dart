import 'package:flutter_test/flutter_test.dart';
import 'package:garde/core/form_draft.dart';

void main() {
  late Map<String, String> store;
  late DateTime now;

  FormDraft make({Duration delay = const Duration(milliseconds: 10)}) => FormDraft(
        key: 'register',
        read: (k) async => store[k],
        write: (k, v) async => store[k] = v,
        delay: delay,
        clock: () => now,
      );

  setUp(() {
    store = {};
    now = DateTime(2026, 12, 14, 10);
  });

  test('enregistre puis retrouve la saisie', () async {
    final d = make();
    d.save({'plate': 'AB 1234', 'name': 'Awa'}, empty: false);
    await d.flush();
    expect(await make().load(), {'plate': 'AB 1234', 'name': 'Awa'});
  });

  test('fermer l\'écran écrit la saisie en attente (rien de perdu)', () async {
    final d = make(delay: const Duration(hours: 1));
    d.save({'name': 'Koffi'}, empty: false);
    d.dispose();
    await Future<void>.delayed(Duration.zero);
    expect((await make().load())?['name'], 'Koffi');
  });

  test('saisie vidée ou validée : plus de brouillon', () async {
    final d = make();
    d.save({'name': 'x'}, empty: false);
    await d.flush();
    d.save({'name': ''}, empty: true);
    await d.flush();
    expect(await make().load(), isNull);

    d.save({'name': 'y'}, empty: false);
    await d.flush();
    await d.clear();
    expect(await make().load(), isNull);
  });

  test('un brouillon de plus de 24 h est ignoré', () async {
    final d = make();
    d.save({'name': 'Vieux'}, empty: false);
    await d.flush();
    now = now.add(const Duration(hours: 25));
    expect(await make().load(), isNull);
  });

  test('contenu corrompu : ignoré sans erreur', () async {
    store['draft:register'] = 'pas du json';
    expect(await make().load(), isNull);
    store['draft:register'] = '{"at":"x","v":1}';
    expect(await make().load(), isNull);
  });
}
