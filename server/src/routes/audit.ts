import type { FastifyPluginAsync } from 'fastify';
import { z } from 'zod';
import { requireAuth, requireOwner } from '../auth.js';
import type { Db } from '../db.js';
import { parse } from '../validate.js';

const uid = z.string().uuid();

const query = z.object({
  filter: z.enum(['all', 'risky', 'keys', 'deletions', 'payments']).default('all'),
  limit: z.coerce.number().int().min(1).max(100).default(50),
  before: z.coerce.number().int().positive().optional(),
});

// Filtres du journal. « risky » : véhicule sécurisé remis SANS la clé du client.
const WHERE: Record<string, string> = {
  all: 'TRUE',
  risky: `a.action = 'vehicle.collect' AND a.details->>'pickupMethod' = 'manual' AND a.details->>'secured' = 'true'`,
  keys: `a.action IN ('vehicle.enroll', 'vehicle.keyreset')`,
  deletions: `a.action = 'vehicle.delete'`,
  payments: `a.action IN ('payment.add', 'vehicle.price')`,
};

/** Journal d'activité d'un centre : réservé au propriétaire. */
export const auditRoutes =
  (db: Db): FastifyPluginAsync =>
  async (app) => {
    app.addHook('preHandler', requireAuth);

    app.get<{ Params: { id: string } }>('/centers/:id/audit', async (req) => {
      parse(uid, req.params.id);
      await requireOwner(db, req.user.sub, req.params.id);
      const q = parse(query, req.query);
      const { rows } = await db.query(
        `SELECT a.id, a.action, a.at, a.entity_id, a.details, a.user_id, u.name AS user_name,
                v.plate, v.type, v.code
           FROM audit_log a
           LEFT JOIN users u ON u.id = a.user_id
           LEFT JOIN vehicles v ON v.id = a.entity_id
          WHERE a.center_id = $1 AND (${WHERE[q.filter]}) AND ($2::bigint IS NULL OR a.id < $2::bigint)
          ORDER BY a.id DESC LIMIT $3`,
        [req.params.id, q.before ?? null, q.limit],
      );
      const risky = await db.query<{ n: string }>(
        `SELECT count(*) AS n FROM audit_log a WHERE a.center_id = $1 AND (${WHERE.risky}) AND a.at > now() - interval '30 days'`,
        [req.params.id],
      );
      return {
        entries: rows.map((r) => {
          const d = (r.details ?? {}) as Record<string, unknown>;
          return {
            id: Number(r.id),
            action: r.action,
            at: (r.at as Date).toISOString(),
            userId: r.user_id,
            userName: r.user_name ?? null,
            vehicleId: r.entity_id,
            // Véhicule supprimé : la plaque est conservée dans les détails de la suppression.
            plate: r.plate ?? (typeof d.plate === 'string' ? d.plate : ''),
            type: r.type ?? null,
            code: r.code ?? null,
            details: d,
          };
        }),
        nextBefore: rows.length === q.limit ? Number(rows[rows.length - 1]!.id) : null,
        riskyLast30Days: Number(risky.rows[0]?.n ?? 0),
      };
    });
  };
