import 'package:flutter_test/flutter_test.dart';
import 'package:garde/sync/audit_service.dart';

void main() {
  test('reconnaît une remise sans la clé du client', () {
    final e = AuditEntry.fromJson({
      'id': 12,
      'action': 'vehicle.collect',
      'at': '2026-12-04T09:00:00.000Z',
      'userName': 'Awa',
      'vehicleId': 'v1',
      'plate': 'AB 1234 RB',
      'details': {'pickupMethod': 'manual', 'secured': true, 'unpaid': 0},
    })!;
    expect(e.isRisky, isTrue);
    expect(e.userName, 'Awa');
  });

  test('une remise avec la clé ou sur un véhicule non sécurisé n\'est pas à risque', () {
    AuditEntry entry(Map<String, Object?> d) => AuditEntry.fromJson({
          'id': 1,
          'action': 'vehicle.collect',
          'at': '2026-12-04T09:00:00.000Z',
          'details': d,
        })!;
    expect(entry({'pickupMethod': 'key', 'secured': true}).isRisky, isFalse);
    expect(entry({'pickupMethod': 'manual', 'secured': false}).isRisky, isFalse);
  });

  test('ignore les lignes mal formées', () {
    expect(AuditEntry.fromJson('x'), isNull);
    expect(AuditEntry.fromJson({'id': 'a', 'action': 'x', 'at': 'y'}), isNull);
    expect(AuditEntry.fromJson({'id': 1, 'action': 'x', 'at': 'pas une date'}), isNull);
  });
}
