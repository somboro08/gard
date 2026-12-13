import cors from '@fastify/cors';
import jwt from '@fastify/jwt';
import rateLimit from '@fastify/rate-limit';
import Fastify, { type FastifyInstance } from 'fastify';
import type { Config } from './config.js';
import type { Db } from './db.js';
import { ApiError } from './errors.js';
import { Notifier } from './notifier.js';
import { noopPush, type PushSender } from './push.js';
import { adminRoutes } from './routes/admin.js';
import { appConfigRoutes } from './routes/app-config.js';
import { auditRoutes } from './routes/audit.js';
import { SettingsStore } from './settings.js';
import { deviceRoutes } from './routes/devices.js';
import { publicRoutes } from './routes/public.js';
import { authRoutes } from './routes/auth.js';
import { centerRoutes } from './routes/centers.js';
import { paymentRoutes } from './routes/payments.js';
import { vehicleRoutes } from './routes/vehicles.js';

export interface AppOptions {
  config: Config;
  db: Db;
  /** Désactivable pour les tests. */
  rateLimit?: boolean;
  logger?: boolean;
  /** Fournisseur de notifications push (par défaut : désactivé). */
  push?: PushSender;
}

declare module 'fastify' {
  interface FastifyInstance {
    notifier: Notifier;
  }
}

export async function buildApp(opts: AppOptions): Promise<FastifyInstance & { notifier: Notifier }> {
  const { config, db } = opts;
  const app = Fastify({
    logger: opts.logger ?? false,
    bodyLimit: 64 * 1024,
    // Derrière un reverse proxy (nginx, Caddy…), l'IP réelle vient de X-Forwarded-For.
    trustProxy: config.isProd,
  });

  await app.register(cors, { origin: config.corsOrigin });
  await app.register(jwt, { secret: config.jwtSecret, sign: { expiresIn: config.accessTtlSeconds } });
  if (opts.rateLimit ?? true) {
    await app.register(rateLimit, { global: true, max: 300, timeWindow: '1 minute' });
  }

  app.setErrorHandler((err, req, reply) => {
    if (err instanceof ApiError) {
      return reply.status(err.status).send({ error: err.code, message: err.message });
    }
    const e = err as { statusCode?: number; code?: string; message: string };
    if (e.statusCode === 429) {
      return reply.status(429).send({ error: 'rate_limited', message: 'Trop de tentatives, réessayez plus tard.' });
    }
    if (e.statusCode && e.statusCode >= 400 && e.statusCode < 500) {
      return reply.status(e.statusCode).send({ error: 'bad_request', message: e.message });
    }
    req.log.error(err);
    return reply.status(500).send({ error: 'internal', message: 'Erreur interne.' });
  });
  app.setNotFoundHandler((_req, reply) =>
    reply.status(404).send({ error: 'not_found', message: 'Route inconnue.' }),
  );

  app.get('/health', async () => {
    await db.query('SELECT 1');
    return { ok: true };
  });

  const settings = new SettingsStore(db);

  // Maintenance : l'API refuse tout sauf l'état de santé, la configuration publique, la console
  // d'administration et la déconnexion (l'application affiche le message et réessaiera).
  app.addHook('onRequest', async (req, reply) => {
    const path = req.url.split('?')[0] ?? '';
    if (path === '/health' || path === '/app/config' || path.startsWith('/admin') || path === '/auth/logout') return;
    const s = await settings.get();
    if (s.maintenanceOn) {
      return reply.status(503).send({ error: 'maintenance', message: s.maintenanceMessage });
    }
  });

  await app.register(appConfigRoutes(db, settings));
  await app.register(authRoutes(db, config, settings), { prefix: '/auth' });
  await app.register(centerRoutes(db));
  const notifier = new Notifier(db, opts.push ?? noopPush, app.log, config.displayTimeZone);
  app.decorate('notifier', notifier);
  await app.register(deviceRoutes(db));
  await app.register(publicRoutes(db, notifier));
  await app.register(vehicleRoutes(db, notifier));
  await app.register(paymentRoutes(db));
  await app.register(auditRoutes(db));
  await app.register(adminRoutes(db, config, settings, notifier));
  return app as FastifyInstance & { notifier: Notifier };
}
