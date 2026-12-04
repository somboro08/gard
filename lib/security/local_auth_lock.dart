import 'package:local_auth/local_auth.dart';

import 'pin_store.dart';

/// Empreinte / visage / verrouillage d'écran via le système (plugin local_auth).
class LocalAuthLock implements DeviceLock {
  LocalAuthLock([LocalAuthentication? auth]) : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;

  @override
  Future<bool> isAvailable() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> authenticate(String reason) async {
    try {
      return await _auth.authenticate(localizedReason: reason);
    } catch (_) {
      return false; // annulé, trop d'essais, matériel indisponible…
    }
  }
}
