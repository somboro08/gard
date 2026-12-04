import 'package:flutter_test/flutter_test.dart';
import 'package:garde/security/pickup_crypto.dart';
import 'package:garde/security/pin_store.dart';

void main() {
  late MemorySecretStore secrets;
  late DateTime now;
  late PinStore pin;

  setUp(() {
    secrets = MemorySecretStore();
    now = DateTime(2026, 12, 4, 10);
    // Peu d'itérations : le test vérifie la logique, pas la lenteur du calcul.
    pin = PinStore(secrets, clock: () => now, iterations: 10);
  });

  test('aucun code au départ, puis un code enregistré', () async {
    expect(await pin.isSet(), isFalse);
    await pin.set('4821');
    expect(await pin.isSet(), isTrue);
  });

  test('le code n\'est jamais stocké en clair', () async {
    await pin.set('4821');
    expect(secrets.data.values.any((v) => v.contains('4821')), isFalse);
  });

  test('bon code accepté, mauvais code refusé', () async {
    await pin.set('4821');
    expect((await pin.verify('4821')).isOk, isTrue);
    final bad = await pin.verify('1234');
    expect(bad.outcome, PinOutcome.wrong);
    expect(bad.attemptsLeft, 4);
  });

  test('format invalide refusé', () async {
    expect(() => pin.set('12'), throwsArgumentError);
    expect(() => pin.set('abcd'), throwsArgumentError);
    expect(() => pin.set('1234567'), throwsArgumentError);
    await pin.set('123456');
    expect((await pin.verify('12ab')).isOk, isFalse);
  });

  test('cinq erreurs bloquent, même avec le bon code, puis le blocage expire', () async {
    await pin.set('4821');
    for (var i = 0; i < 4; i++) {
      expect((await pin.verify('0000')).outcome, PinOutcome.wrong);
    }
    final fifth = await pin.verify('0000');
    expect(fifth.outcome, PinOutcome.locked);
    expect((await pin.verify('4821')).outcome, PinOutcome.locked);

    now = now.add(const Duration(minutes: 6));
    expect((await pin.verify('4821')).isOk, isTrue);
  });

  test('un succès remet le compteur d\'erreurs à zéro', () async {
    await pin.set('4821');
    await pin.verify('0000');
    await pin.verify('0000');
    expect((await pin.verify('4821')).isOk, isTrue);
    expect((await pin.verify('0000')).attemptsLeft, 4);
  });

  test('changer de code remplace l\'ancien', () async {
    await pin.set('4821');
    await pin.set('9999');
    expect((await pin.verify('4821')).isOk, isFalse);
    expect((await pin.verify('9999')).isOk, isTrue);
  });
}
