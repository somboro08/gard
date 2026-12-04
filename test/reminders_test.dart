import 'package:flutter_test/flutter_test.dart';
import 'package:garde/data/models.dart';
import 'package:garde/notifications/reminders.dart';

Vehicle _v(String id, DateTime due, {String plate = 'AB 1234 RB', VehicleType type = VehicleType.moto, DateTime? collected}) =>
    Vehicle(
      id: id,
      centerId: 'c1',
      code: '123456',
      plate: plate,
      type: type,
      ownerName: 'Kofi',
      ownerPhone: '',
      note: '',
      depositedAt: due.subtract(const Duration(hours: 24)),
      dueAt: due,
      collectedAt: collected,
    );

void main() {
  final now = DateTime(2026, 12, 4, 10);

  test('programme « fin de garde proche » puis « délai dépassé »', () {
    final r = planReminders([_v('a', now.add(const Duration(hours: 5)))], now, centerNames: {'c1': 'Marché'});
    expect(r.map((e) => e.kind), [ReminderKind.soon, ReminderKind.overdue]);
    expect(r[0].at, now.add(const Duration(hours: 4, minutes: 30)));
    expect(r[1].at, now.add(const Duration(hours: 5)));
    expect(r[0].body, contains('Moto AB 1234 RB'));
    expect(r[0].body, contains('15:00'));
    expect(r[0].body, contains('Marché'));
  });

  test('ignore les véhicules déjà remis et les instants passés', () {
    final r = planReminders([
      _v('remis', now.add(const Duration(hours: 2)), collected: now),
      _v('retard', now.subtract(const Duration(hours: 1))),
      _v('bientot', now.add(const Duration(minutes: 10))),
    ], now);
    // « bientot » : l'échéance est dans 10 min, le rappel de 30 min avant est déjà passé.
    expect(r.map((e) => '${e.vehicleId}:${e.kind.name}'), ['bientot:overdue']);
  });

  test('trié par heure et limité au nombre demandé', () {
    final vs = [for (var i = 0; i < 50; i++) _v('v$i', now.add(Duration(hours: 2 + i)))];
    final r = planReminders(vs, now, max: 10);
    expect(r.length, 10);
    for (var i = 1; i < r.length; i++) {
      expect(r[i].at.isBefore(r[i - 1].at), isFalse);
    }
  });

  test('identifiants stables, positifs et distincts', () {
    final a = reminderId('v1', ReminderKind.soon);
    expect(a, reminderId('v1', ReminderKind.soon));
    expect(a, isNot(reminderId('v1', ReminderKind.overdue)));
    expect(a, isNot(reminderId('v2', ReminderKind.soon)));
    expect(a, greaterThanOrEqualTo(0));
    expect(a, lessThanOrEqualTo(0x7fffffff));
  });

  test('libellé sans plaque et type « autre »', () {
    expect(vehicleLabel(_v('a', now, plate: '', type: VehicleType.velo)), 'Vélo');
    expect(vehicleLabel(_v('a', now, plate: '', type: VehicleType.autre)), 'Véhicule');
  });
}
