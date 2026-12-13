import type { Db } from './db.js';
import type { PushMessage, PushSender } from './push.js';

type Log = { error: (...a: unknown[]) => void };

export interface VehicleInfo {
  id: string;
  centerId: string;
  plate: string;
  type: string;
  code?: string;
  dueAt?: Date;
}

const TYPE_LABEL: Record<string, string> = { moto: 'Moto', velo: 'Vélo', voiture: 'Voiture', autre: 'Véhicule' };

/** « Moto AB 1234 RB » ou « Moto » si pas de plaque. */
export function vehicleLabel(v: Pick<VehicleInfo, 'plate' | 'type'>): string {
  const t = TYPE_LABEL[v.type] ?? 'Véhicule';
  return v.plate ? `${t} ${v.plate}` : t;
}

/**
 * Envoie les notifications sans jamais ralentir ni faire échouer une requête :
 * les envois partent en arrière-plan ; les erreurs sont journalisées. [flush] attend la fin (tests).
 */
export class Notifier {
  private pending = new Set<Promise<void>>();

  constructor(
    private readonly db: Db,
    private readonly sender: PushSender,
    readonly log: Log = console,
    private readonly timeZone = 'Africa/Porto-Novo',
  ) {}

  get enabled(): boolean {
    return this.sender.enabled;
  }

  time(d: Date): string {
    return new Intl.DateTimeFormat('fr-FR', { hour: '2-digit', minute: '2-digit', timeZone: this.timeZone }).format(d);
  }

  private track(p: Promise<void>): void {
    if (!this.sender.enabled) return;
    const t = p.catch((e) => this.log.error(e)).finally(() => this.pending.delete(t));
    this.pending.add(t);
  }

  /** Tâche d'arrière-plan (préparation d'un message) : suivie par [flush], erreurs journalisées. */
  background(fn: () => Promise<void>): void {
    this.track(fn());
  }

  async flush(): Promise<void> {
    while (this.pending.size) await Promise.all([...this.pending]);
  }

  private async deliver(tokens: string[], msg: PushMessage, table: 'devices' | 'client_devices'): Promise<void> {
    if (tokens.length === 0) return;
    const dead = await this.sender.send(tokens, msg);
    if (dead.length) await this.db.query(`DELETE FROM ${table} WHERE token = ANY($1::text[])`, [dead]);
  }

  /** Tous les membres du centre sauf [exceptUserId] (qui reçoit déjà une confirmation locale). */
  toMembers(centerId: string, exceptUserId: string | null, msg: PushMessage): void {
    this.track(
      (async () => {
        const { rows } = await this.db.query<{ token: string }>(
          `SELECT DISTINCT d.token FROM devices d
             JOIN center_members m ON m.user_id = d.user_id
            WHERE m.center_id = $1 AND ($2::uuid IS NULL OR d.user_id <> $2::uuid)`,
          [centerId, exceptUserId],
        );
        await this.deliver(rows.map((r) => r.token), msg, 'devices');
      })(),
    );
  }

  /** Propriétaires du centre seulement (alertes sensibles). */
  toOwners(centerId: string, exceptUserId: string | null, msg: PushMessage): void {
    this.track(
      (async () => {
        const { rows } = await this.db.query<{ token: string }>(
          `SELECT DISTINCT d.token FROM devices d
             JOIN center_members m ON m.user_id = d.user_id AND m.role = 'owner'
            WHERE m.center_id = $1 AND ($2::uuid IS NULL OR d.user_id <> $2::uuid)`,
          [centerId, exceptUserId],
        );
        await this.deliver(rows.map((r) => r.token), msg, 'devices');
      })(),
    );
  }

  /** Les téléphones abonnés à ce véhicule (clés du client). */
  toClient(vehicleId: string, msg: PushMessage): void {
    this.track(
      (async () => {
        const { rows } = await this.db.query<{ token: string }>(
          'SELECT token FROM client_devices WHERE vehicle_id = $1',
          [vehicleId],
        );
        await this.deliver(rows.map((r) => r.token), msg, 'client_devices');
      })(),
    );
  }

  /**
   * Message à tous les téléphones (console d'administration). Attend la fin de l'envoi et renvoie
   * le nombre d'appareils visés. [accounts] : membres connectés ; [clients] : téléphones de clients.
   */
  async broadcast(audience: 'accounts' | 'clients' | 'all', msg: PushMessage): Promise<{ accounts: number; clients: number }> {
    const out = { accounts: 0, clients: 0 };
    if (audience !== 'clients') {
      const { rows } = await this.db.query<{ token: string }>('SELECT DISTINCT token FROM devices');
      out.accounts = rows.length;
      await this.deliver(rows.map((r) => r.token), msg, 'devices');
    }
    if (audience !== 'accounts') {
      const { rows } = await this.db.query<{ token: string }>('SELECT DISTINCT token FROM client_devices');
      out.clients = rows.length;
      await this.deliver(rows.map((r) => r.token), msg, 'client_devices');
    }
    return out;
  }
}
