import type { Db } from './db.js';

/** Réglages globaux pilotés depuis la console d'administration. */
export interface AppSettings {
  /** Application en maintenance : l'API refuse les écritures et l'appli affiche le message. */
  maintenanceOn: boolean;
  maintenanceMessage: string;
  /** Version minimale de l'application ('' = aucune) : en dessous, mise à jour obligatoire. */
  minVersion: string;
  /** Dernière version publiée ('' = inconnue) : proposée, non imposée. */
  latestVersion: string;
  updateUrl: string;
  /** Les nouvelles inscriptions sont-elles ouvertes ? */
  signupsEnabled: boolean;
  /** Numéro du support (WhatsApp / appel), format international sans espaces ; '' = non affiché. */
  supportPhone: string;
  supportEmail: string;
}

export const DEFAULT_SETTINGS: AppSettings = {
  maintenanceOn: false,
  maintenanceMessage: 'Garde est en maintenance. Vos données restent sur votre téléphone ; tout sera synchronisé au retour du service.',
  minVersion: '',
  latestVersion: '',
  updateUrl: '',
  signupsEnabled: true,
  supportPhone: '',
  supportEmail: '',
};

const VERSION_RE = /^\d+(\.\d+){0,2}$/;

/** Compare « 1.2.10 » et « 1.2.9 » numériquement. Renvoie <0, 0 ou >0. */
export function compareVersions(a: string, b: string): number {
  const pa = a.split('.').map((n) => Number.parseInt(n, 10) || 0);
  const pb = b.split('.').map((n) => Number.parseInt(n, 10) || 0);
  for (let i = 0; i < 3; i++) {
    const d = (pa[i] ?? 0) - (pb[i] ?? 0);
    if (d !== 0) return d;
  }
  return 0;
}

export function isValidVersion(v: string): boolean {
  return v === '' || VERSION_RE.test(v);
}

/** Lecture / écriture des réglages, avec un petit cache pour ne pas interroger la base à chaque requête. */
export class SettingsStore {
  private cache: { at: number; value: AppSettings } | null = null;

  constructor(
    private readonly db: Db,
    private readonly ttlMs = 5000,
  ) {}

  async get(): Promise<AppSettings> {
    const now = Date.now();
    if (this.cache && now - this.cache.at < this.ttlMs) return this.cache.value;
    const { rows } = await this.db.query<{ key: string; value: unknown }>('SELECT key, value FROM app_settings');
    const out: Record<string, unknown> = { ...DEFAULT_SETTINGS };
    for (const r of rows) if (r.key in DEFAULT_SETTINGS) out[r.key] = r.value;
    const value = out as unknown as AppSettings;
    this.cache = { at: now, value };
    return value;
  }

  async update(patch: Partial<AppSettings>): Promise<AppSettings> {
    for (const [key, value] of Object.entries(patch)) {
      if (!(key in DEFAULT_SETTINGS) || value === undefined) continue;
      await this.db.query(
        `INSERT INTO app_settings(key, value, updated_at) VALUES ($1, $2::jsonb, now())
         ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = now()`,
        [key, JSON.stringify(value)],
      );
    }
    this.cache = null;
    return this.get();
  }
}
