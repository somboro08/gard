import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';

import 'pickup_crypto.dart';

enum PinOutcome { ok, wrong, locked }

class PinResult {
  const PinResult(this.outcome, {this.attemptsLeft = 0, this.lockedUntil});

  final PinOutcome outcome;
  final int attemptsLeft;
  final DateTime? lockedUntil;

  bool get isOk => outcome == PinOutcome.ok;
}

/// Code secret de l'appli (repli quand le téléphone n'a ni empreinte ni verrouillage d'écran).
/// Seul un condensé salé est conservé dans le coffre du téléphone ; trop d'erreurs bloquent
/// quelques minutes, pour qu'on ne puisse pas deviner un code à 4 chiffres en essayant tout.
class PinStore {
  PinStore(
    this._store, {
    DateTime Function()? clock,
    this.iterations = 20000,
    this.maxAttempts = 5,
    this.lockDuration = const Duration(minutes: 5),
  }) : _now = clock ?? DateTime.now;

  final SecretStore _store;
  final DateTime Function() _now;
  final int iterations;
  final int maxAttempts;
  final Duration lockDuration;

  static const minLength = 4;
  static const maxLength = 6;

  static const _hashKey = 'pin_hash';
  static const _saltKey = 'pin_salt';
  static const _failsKey = 'pin_fails';
  static const _lockKey = 'pin_lock_until';

  static bool isValidFormat(String pin) => RegExp('^[0-9]{$minLength,$maxLength}\$').hasMatch(pin);

  Future<bool> isSet() async => (await _store.read(_hashKey)) != null;

  Future<String> _derive(String pin, List<int> salt) async {
    final algo = Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: iterations, bits: 256);
    final key = await algo.deriveKeyFromPassword(password: pin, nonce: salt);
    return base64Url.encode(await key.extractBytes());
  }

  /// Définit (ou remplace) le code. Lève [ArgumentError] si le format est invalide.
  Future<void> set(String pin) async {
    if (!isValidFormat(pin)) throw ArgumentError('Le code doit comporter $minLength à $maxLength chiffres.');
    final salt = PickupCrypto.randomBytes(16);
    await _store.write(_saltKey, base64Url.encode(salt));
    await _store.write(_hashKey, await _derive(pin, salt));
    await _store.write(_failsKey, '0');
    await _store.delete(_lockKey);
  }

  Future<DateTime?> lockedUntil() async {
    final raw = await _store.read(_lockKey);
    final ms = raw == null ? null : int.tryParse(raw);
    if (ms == null) return null;
    final until = DateTime.fromMillisecondsSinceEpoch(ms);
    return until.isAfter(_now()) ? until : null;
  }

  Future<PinResult> verify(String pin) async {
    final until = await lockedUntil();
    if (until != null) return PinResult(PinOutcome.locked, lockedUntil: until);

    final hash = await _store.read(_hashKey);
    final saltRaw = await _store.read(_saltKey);
    if (hash == null || saltRaw == null) return const PinResult(PinOutcome.wrong);

    final ok = isValidFormat(pin) && _constantTimeEquals(await _derive(pin, base64Url.decode(saltRaw)), hash);
    if (ok) {
      await _store.write(_failsKey, '0');
      await _store.delete(_lockKey);
      return const PinResult(PinOutcome.ok);
    }
    final fails = (int.tryParse(await _store.read(_failsKey) ?? '') ?? 0) + 1;
    if (fails >= maxAttempts) {
      final lock = _now().add(lockDuration);
      await _store.write(_failsKey, '0');
      await _store.write(_lockKey, '${lock.millisecondsSinceEpoch}');
      return PinResult(PinOutcome.locked, lockedUntil: lock);
    }
    await _store.write(_failsKey, '$fails');
    return PinResult(PinOutcome.wrong, attemptsLeft: maxAttempts - fails);
  }

  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}

/// Verrouillage de l'appareil (empreinte, visage, schéma, code d'écran).
abstract class DeviceLock {
  /// Le téléphone a-t-il un moyen de s'authentifier (empreinte ou verrouillage d'écran) ?
  Future<bool> isAvailable();

  /// Demande à l'utilisateur de s'authentifier. False = refusé ou annulé.
  Future<bool> authenticate(String reason);
}

/// Présence du propriétaire du téléphone : empreinte / verrouillage d'écran si disponibles,
/// sinon code secret de l'appli ([PinStore]). L'interface (saisie du code) est dans l'écran.
class UserPresence {
  UserPresence({required this.lock, required this.pin});

  final DeviceLock lock;
  final PinStore pin;

  @visibleForTesting
  static UserPresence fake({bool lockAvailable = true, bool lockResult = true, required PinStore pin}) =>
      UserPresence(lock: _FakeLock(lockAvailable, lockResult), pin: pin);
}

class _FakeLock implements DeviceLock {
  _FakeLock(this.available, this.result);

  final bool available;
  final bool result;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<bool> authenticate(String reason) async => result;
}
