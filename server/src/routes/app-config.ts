import type { FastifyPluginAsync } from 'fastify';
import type { Db } from '../db.js';
import type { SettingsStore } from '../settings.js';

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
  };
