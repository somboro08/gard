import type { Db } from './db.js';
import { type Notifier, vehicleLabel } from './notifier.js';

export const SOON_MINUTES = 30;

interface Row {
  id: string;
  center_id: string;
  plate: string;
  type: string;
  due_at: Date;
  center_name: string;
}

/**
 * Rappels d'échéance pour les CLIENTS abonnés (leur téléphone n'a pas la base du centre).
 * Les agents/propriétaires ont leurs rappels programmés localement sur leur téléphone (même hors-ligne).
 * Chaque rappel n'est envoyé qu'une fois (colonnes *_notified_at, mises à jour atomiquement).
 */
export async function runDueCheck(db: Db, notifier: Notifier, now = new Date()): Promise<{ soon: number; overdue: number }> {
  const sub = 'EXISTS (SELECT 1 FROM client_devices cd WHERE cd.vehicle_id = v.id)';
  const cols = `v.id, v.center_id, v.plate, v.type, v.due_at, (SELECT name FROM centers c WHERE c.id = v.center_id) AS center_name`;

  const overdue = await db.query<Row>(
    `UPDATE vehicles v SET overdue_notified_at = $1, soon_notified_at = COALESCE(soon_notified_at, $1)
      WHERE v.collected_at IS NULL AND v.overdue_notified_at IS NULL AND v.due_at <= $1 AND ${sub}
      RETURNING ${cols}`,
    [now],
  );
  for (const r of overdue.rows) {
    notifier.toClient(r.id, {
      title: 'Délai de garde dépassé',
      body: `${vehicleLabel(r)} (${r.center_name}) : le délai de garde est dépassé. Passez le récupérer.`,
      data: { type: 'overdue', vehicleId: r.id, centerId: r.center_id },
    });
  }

  const soon = await db.query<Row>(
    `UPDATE vehicles v SET soon_notified_at = $1
      WHERE v.collected_at IS NULL AND v.soon_notified_at IS NULL AND v.due_at > $1
        AND v.due_at <= $1::timestamptz + make_interval(mins => $2) AND ${sub}
      RETURNING ${cols}`,
    [now, SOON_MINUTES],
  );
  for (const r of soon.rows) {
    notifier.toClient(r.id, {
      title: 'Échéance proche',
      body: `${vehicleLabel(r)} (${r.center_name}) : le délai de garde se termine à ${notifier.time(r.due_at)}.`,
      data: { type: 'soon', vehicleId: r.id, centerId: r.center_id },
    });
  }
  return { soon: soon.rowCount ?? 0, overdue: overdue.rowCount ?? 0 };
}

/** Vérification périodique (une instance). Retourne la fonction d'arrêt. */
export function startDueWatcher(db: Db, notifier: Notifier, log: { error: (...a: unknown[]) => void }, everyMs = 60_000): () => void {
  let running = false;
  const timer = setInterval(async () => {
    if (running) return;
    running = true;
    try {
      await runDueCheck(db, notifier);
    } catch (e) {
      log.error(e);
    } finally {
      running = false;
    }
  }, everyMs);
  timer.unref();
  return () => clearInterval(timer);
}
