import type { FastifyPluginAsync } from 'fastify';
import { z } from 'zod';
import { requireAuth } from '../auth.js';
import type { Db } from '../db.js';
import { parse } from '../validate.js';

const body = z.object({
  token: z.string().min(20).max(4096),
  platform: z.enum(['android', 'ios']).default('android'),
});

/** Jeton de notification du téléphone de l'utilisateur connecté (un jeton = un téléphone = un compte). */
export const deviceRoutes =
  (db: Db): FastifyPluginAsync =>
  async (app) => {
    app.addHook('preHandler', requireAuth);

    app.post('/devices', async (req, reply) => {
      const b = parse(body, req.body);
      // Si ce téléphone était rattaché à un autre compte (téléphone partagé), il passe au compte courant.
      await db.query(
        `INSERT INTO devices(token, user_id, platform) VALUES ($1, $2, $3)
         ON CONFLICT (token) DO UPDATE SET user_id = EXCLUDED.user_id, platform = EXCLUDED.platform, last_seen_at = now()`,
        [b.token, req.user.sub, b.platform],
      );
      return reply.status(204).send();
    });

    // À la déconnexion : ce téléphone ne reçoit plus les notifications de ce compte.
    app.post('/devices/unregister', async (req, reply) => {
      const b = parse(z.object({ token: z.string().min(20).max(4096) }), req.body);
      await db.query('DELETE FROM devices WHERE token = $1 AND user_id = $2', [b.token, req.user.sub]);
      return reply.status(204).send();
    });
  };
