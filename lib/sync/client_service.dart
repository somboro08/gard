import '../net/api_client.dart';
import '../net/api_exception.dart';
import 'mappers.dart';

/// Ce que le centre a enregistré comme clé pour un véhicule, comparé à celle de ce téléphone.
enum KeyStatus {
  /// La clé du centre est celle de ce téléphone.
  match,

  /// Le centre a enregistré une AUTRE clé : à signaler au propriétaire du centre.
  mismatch,

  /// Le centre n'a plus de clé pour ce véhicule (réinitialisée).
  notSecured,

  /// Véhicule déjà remis.
  collected,

  /// Impossible de vérifier (hors-ligne, véhicule inconnu du centre…).
  unknown,
}

/// Opérations du téléphone d'un client : sans compte, elles ne demandent aucune connexion.
class ClientService {
  ClientService(this._api);

  final ApiClient _api;

  bool get available => _api.isConfigured;

  Future<KeyStatus> keyStatus(String vehicleId, String localPublicKey) async {
    if (!_api.isConfigured) return KeyStatus.unknown;
    try {
      final j = asMap(await _api.get('/public/vehicles/$vehicleId/key', auth: false));
      if (j['collected'] == true) return KeyStatus.collected;
      final key = j['ownerKey'];
      if (key is! String || key.isEmpty) return KeyStatus.notSecured;
      return key == localPublicKey ? KeyStatus.match : KeyStatus.mismatch;
    } on ApiException {
      return KeyStatus.unknown;
    }
  }

  /// Abonne cet appareil aux notifications du véhicule. Faux si impossible pour l'instant.
  Future<bool> subscribe(String vehicleId, {required String token, required String sig}) async {
    if (!_api.isConfigured) return false;
    try {
      await _api.post('/public/vehicles/$vehicleId/push', body: {'token': token, 'sig': sig}, auth: false);
      return true;
    } on ApiException {
      return false;
    }
  }
}
