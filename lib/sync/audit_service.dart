import '../net/api_client.dart';
import 'mappers.dart';

enum AuditFilter {
  all('all', 'Tout'),
  risky('risky', 'Remises sans clé'),
  keys('keys', 'Clés'),
  deletions('deletions', 'Suppressions'),
  payments('payments', 'Paiements');

  const AuditFilter(this.value, this.label);

  final String value;
  final String label;
}

/// Une ligne du journal d'activité d'un centre.
class AuditEntry {
  const AuditEntry({
    required this.id,
    required this.action,
    required this.at,
    required this.userName,
    required this.vehicleId,
    required this.plate,
    required this.details,
  });

  final int id;
  final String action;
  final DateTime at;
  final String? userName;
  final String? vehicleId;
  final String plate;
  final Map<String, Object?> details;

  /// Véhicule sécurisé remis sans la clé du téléphone du client.
  bool get isRisky =>
      action == 'vehicle.collect' && details['pickupMethod'] == 'manual' && details['secured'] == true;

  static AuditEntry? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final action = json['action'];
    final at = DateTime.tryParse('${json['at']}');
    if (id is! num || action is! String || at == null) return null;
    final d = json['details'];
    return AuditEntry(
      id: id.toInt(),
      action: action,
      at: at.toLocal(),
      userName: json['userName'] as String?,
      vehicleId: json['vehicleId'] as String?,
      plate: (json['plate'] as String?) ?? '',
      details: d is Map ? Map<String, Object?>.from(d) : const {},
    );
  }
}

class AuditPageData {
  const AuditPageData({required this.entries, required this.nextBefore, required this.riskyLast30Days});

  final List<AuditEntry> entries;
  final int? nextBefore;
  final int riskyLast30Days;
}

/// Journal d'activité (propriétaire uniquement, nécessite Internet).
class AuditService {
  AuditService(this._api);

  final ApiClient _api;

  Future<AuditPageData> load(String centerId, {AuditFilter filter = AuditFilter.all, int? before}) async {
    final j = asMap(await _api.get(
      '/centers/$centerId/audit',
      query: {
        'filter': filter.value,
        'limit': '30',
        if (before != null) 'before': '$before',
      },
    ));
    final next = j['nextBefore'];
    final risky = j['riskyLast30Days'];
    return AuditPageData(
      entries: [
        for (final e in asMapList(j['entries']))
          if (AuditEntry.fromJson(e) != null) AuditEntry.fromJson(e)!,
      ],
      nextBefore: next is num ? next.toInt() : null,
      riskyLast30Days: risky is num ? risky.toInt() : 0,
    );
  }

  /// Remplace la clé d'un véhicule (téléphone du client perdu ou enrôlement douteux).
  /// Réservé au propriétaire, après contrôle d'identité en personne ; le motif est conservé.
  Future<void> resetKey(String vehicleId, {required String reason}) async {
    await _api.post('/vehicles/$vehicleId/owner-key/reset', body: {'reason': reason});
  }
}
