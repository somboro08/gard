import type { FastifyPluginAsync } from 'fastify';
import { z } from 'zod';
import type { Db } from '../db.js';
import { notFound } from '../errors.js';
import type { Notifier } from '../notifier.js';
import { B64URL_SIG, pushMessage, verifyEd25519 } from '../pickup.js';
import { parse } from '../validate.js';

const uid = z.string().uuid();
const strict = { config: { rateLimit: { max: 30, timeWindow: '1 minute' } } };

/**
 * Routes sans compte : le téléphone d'un client n'a pas de compte, il s'authentifie par la
 * clé enrôlée au dépôt (signature). L'identifiant d'un véhicule est un UUID non devinable.
 */
export const publicRoutes =
  (db: Db, _notifier: Notifier): FastifyPluginAsync =>
  async (app) => {
    // Le client contrôle que la clé enregistrée pour son véhicule est bien la sienne
    // (détecte un agent qui aurait enrôlé une autre clé). Une clé publique n'est pas un secret.
    app.get<{ Params: { id: string } }>('/public/vehicles/:id/key', strict, async (req) => {
      parse(uid, req.params.id);
      const { rows } = await db.query<{ owner_key: string | null; collected_at: Date | null }>(
        'SELECT owner_key, collected_at FROM vehicles WHERE id = $1',
        [req.params.id],
      );
      if (!rows[0]) throw notFound('Véhicule introuvable.');
      return { ownerKey: rows[0].owner_key, collected: rows[0].collected_at !== null };
    });

    // Abonnement du téléphone du client aux notifications de SON véhicule.
    app.post<{ Params: { id: string } }>('/public/vehicles/:id/push', strict, async (req, reply) => {
      parse(uid, req.params.id);
      const b = parse(z.object({ token: z.string().min(20).max(4096), sig: z.string().regex(B64URL_SIG) }), req.body);
      const { rows } = await db.query<{ owner_key: string | null; collected_at: Date | null }>(
        'SELECT owner_key, collected_at FROM vehicles WHERE id = $1',
        [req.params.id],
      );
      const v = rows[0];
      // Même réponse pour « inconnu », « sans clé » et « signature fausse » : rien à deviner.
      if (!v || !v.owner_key || v.collected_at || !verifyEd25519(v.owner_key, pushMessage(req.params.id, b.token), b.sig)) {
        throw notFound('Véhicule introuvable.');
      }
      await db.query(
        `INSERT INTO client_devices(vehicle_id, token) VALUES ($1, $2)
         ON CONFLICT (vehicle_id, token) DO UPDATE SET last_seen_at = now()`,
        [req.params.id, b.token],
      );
      // Au plus 5 téléphones par véhicule (les plus anciens sont retirés).
      await db.query(
        `DELETE FROM client_devices WHERE vehicle_id = $1 AND token NOT IN (
           SELECT token FROM client_devices WHERE vehicle_id = $1 ORDER BY last_seen_at DESC LIMIT 5)`,
        [req.params.id],
      );
      return reply.status(204).send();
    });
  };
