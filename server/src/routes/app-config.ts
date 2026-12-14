import type { FastifyPluginAsync } from 'fastify';
import { z } from 'zod';
import type { Db } from '../db.js';
import { sha256 } from '../crypto.js';
import type { SettingsStore } from '../settings.js';
import { parse } from '../validate.js';

const errorBody = z.object({
  message: z.string().trim().min(1).max(500),
  stack: z.string().max(4000).default(''),
  source: z.string().trim().max(40).default(''),
  version: z.string().trim().max(20).default(''),
  platform: z.string().trim().max(20).default(''),
});

/** Retire ce qui ressemble à des données personnelles (numéros de téléphone) avant stockage. */
const scrub = (t: string) => t.replace(/\+?\d[\d .-]{6,}\d/g, '<n°>');

/**
 * Configuration publique lue par l'application (sans compte) : maintenance, mise à jour
 * obligatoire et annonces à afficher. Légère et sans donnée sensible.
 */
export const appConfigRoutes =
  (db: Db, settings: SettingsStore): FastifyPluginAsync =>
  async (app) => {
    app.get('/app/config', { config: { rateLimit: { max: 60, timeWindow: '1 minute' } } }, async (_req, reply) => {
      const s = await settings.get();
      const { rows } = await db.query(
        `SELECT id, title, body, style, level, audience, dismissible, action_label, action_url, revision, ends_at
           FROM announcements
          WHERE active AND starts_at <= now() AND (ends_at IS NULL OR ends_at > now())
          ORDER BY CASE level WHEN 'critical' THEN 0 WHEN 'warning' THEN 1 ELSE 2 END, starts_at DESC
          LIMIT 10`,
      );
      reply.header('cache-control', 'no-store');
      return {
        serverTime: new Date().toISOString(),
        maintenance: { on: s.maintenanceOn, message: s.maintenanceOn ? s.maintenanceMessage : '' },
        minVersion: s.minVersion || null,
        latestVersion: s.latestVersion || null,
        updateUrl: s.updateUrl || null,
        signupsEnabled: s.signupsEnabled,
        supportPhone: s.supportPhone || null,
        supportEmail: s.supportEmail || null,
        announcements: rows.map((r) => ({
          id: r.id,
          title: r.title,
          body: r.body,
          style: r.style,
          level: r.level,
          audience: r.audience,
          dismissible: r.dismissible,
          actionLabel: r.action_label || null,
          actionUrl: r.action_url || null,
          revision: r.revision,
          endsAt: r.ends_at ? (r.ends_at as Date).toISOString() : null,
        })),
      };
    });

    // Rapports d'erreurs de l'appli (sans compte) : regroupés par empreinte, avec un compteur.
    app.post('/app/errors', { config: { rateLimit: { max: 20, timeWindow: '1 minute' } } }, async (req, reply) => {
      const b = parse(errorBody, req.body);
      const message = scrub(b.message);
      const fingerprint = sha256(`${b.source}|${message.slice(0, 200)}`);
      await db.query(
        `INSERT INTO app_errors(fingerprint, source, message, stack, version, platform)
         VALUES ($1, $2, $3, $4, $5, $6)
         ON CONFLICT (fingerprint) DO UPDATE
           SET count = app_errors.count + 1, last_seen = now(), version = EXCLUDED.version,
               stack = CASE WHEN EXCLUDED.stack <> '' THEN EXCLUDED.stack ELSE app_errors.stack END`,
        [fingerprint, b.source, message, scrub(b.stack), b.version, b.platform],
      );
      // Ménage occasionnel : on garde 90 jours.
      if (Math.random() < 0.02) await db.query("DELETE FROM app_errors WHERE last_seen < now() - interval '90 days'");
      return reply.status(204).send();
    });
  };
