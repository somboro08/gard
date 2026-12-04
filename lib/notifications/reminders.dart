import '../data/models.dart';

enum ReminderKind { soon, overdue }

/// Un rappel à programmer sur le téléphone (fonctionne sans Internet).
class Reminder {
  const Reminder({
    required this.id,
    required this.vehicleId,
    required this.kind,
    required this.at,
    required this.title,
    required this.body,
  });

  final int id;
  final String vehicleId;
  final ReminderKind kind;
  final DateTime at;
  final String title;
  final String body;
}

/// « Moto AB 1234 RB », ou « Moto » sans plaque (« Véhicule » pour un type inconnu).
String vehicleLabel(Vehicle v) {
  final t = v.type == VehicleType.autre ? 'Véhicule' : v.type.label;
  return v.hasPlate ? '$t ${v.plate}' : t;
}

/// Identifiant stable (même véhicule + même type de rappel = même notification : reprogrammer
/// la remplace au lieu de la dupliquer).
int reminderId(String vehicleId, ReminderKind kind) {
  var h = 0x811c9dc5;
  for (final c in '${kind.name}:$vehicleId'.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h & 0x7fffffff;
}

String _hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Rappels à programmer : « fin de garde proche » [lead] avant l'échéance, puis « délai dépassé ».
/// Seuls les véhicules encore en garde et les instants à venir comptent ; on garde les [max]
/// plus proches (le système limite le nombre d'alarmes programmées).
List<Reminder> planReminders(
  Iterable<Vehicle> vehicles,
  DateTime now, {
  Map<String, String> centerNames = const {},
  Duration lead = const Duration(minutes: 30),
  int max = 60,
}) {
  final out = <Reminder>[];
  for (final v in vehicles) {
    if (v.isCollected) continue;
    final label = vehicleLabel(v);
    final center = centerNames[v.centerId];
    final where = center == null || center.isEmpty ? '' : ' · $center';

    final soonAt = v.dueAt.subtract(lead);
    if (soonAt.isAfter(now)) {
      out.add(Reminder(
        id: reminderId(v.id, ReminderKind.soon),
        vehicleId: v.id,
        kind: ReminderKind.soon,
        at: soonAt,
        title: 'Fin de garde proche',
        body: '$label : délai à ${_hm(v.dueAt)}$where',
      ));
    }
    if (v.dueAt.isAfter(now)) {
      out.add(Reminder(
        id: reminderId(v.id, ReminderKind.overdue),
        vehicleId: v.id,
        kind: ReminderKind.overdue,
        at: v.dueAt,
        title: 'Délai de garde dépassé',
        body: '$label n\'a pas été récupéré$where',
      ));
    }
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  return out.length > max ? out.sublist(0, max) : out;
}
