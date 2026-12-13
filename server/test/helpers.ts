import type { FastifyInstance } from 'fastify';
import { buildApp } from '../src/app.js';
import { loadConfig } from '../src/config.js';
import { createDb, type Db } from '../src/db.js';
import { migrate } from '../src/migrate.js';
import type { PushMessage, PushSender } from '../src/push.js';

export const DATABASE_URL =
  process.env.DATABASE_URL ?? 'postgres://postgres@localhost:5433/garde_test';

export interface Ctx {
  app: FastifyInstance & { notifier: import('../src/notifier.js').Notifier };
  db: Db;
  close: () => Promise<void>;
}

/** Base vierge + migrations + application prête à recevoir des requêtes (app.inject). */
/** Fournisseur de notifications factice : enregistre ce qui serait envoyé. */
export class FakePush implements PushSender {
  readonly enabled = true;
  sent: { tokens: string[]; msg: PushMessage }[] = [];
  dead = new Set<string>();
  async send(tokens: string[], msg: PushMessage): Promise<string[]> {
    this.sent.push({ tokens, msg });
    return tokens.filter((t) => this.dead.has(t));
  }
  /** Titres reçus par un jeton donné. */
  titlesFor(token: string): string[] {
    return this.sent.filter((s) => s.tokens.includes(token)).map((s) => s.msg.title);
  }
}

export async function start(opts: { rateLimit?: boolean; push?: PushSender } = {}): Promise<Ctx> {
  const config = loadConfig({
    DATABASE_URL,
    JWT_SECRET: 'test-secret-test-secret-test-secret-123',
    ADMIN_USER: 'boss',
    ADMIN_PASSWORD: 'admin-pass-for-tests',
  });
  const db = createDb(config.databaseUrl);
  await db.query('DROP SCHEMA public CASCADE');
  await db.query('CREATE SCHEMA public');
  await migrate(db);
  const app = await buildApp({ config, db, rateLimit: opts.rateLimit ?? false, push: opts.push });
  return { app, db, close: async () => { await app.close(); await db.end(); } };
}

export interface Res {
  status: number;
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  body: any;
}

export function client(app: FastifyInstance) {
  return async (method: 'GET' | 'POST' | 'PATCH' | 'DELETE', url: string, token?: string, body?: unknown): Promise<Res> => {
    const r = await app.inject({
      method,
      url,
      headers: token ? { authorization: `Bearer ${token}` } : {},
      ...(body === undefined ? {} : { payload: body as object }),
    });
    return { status: r.statusCode, body: r.body ? JSON.parse(r.body) : null };
  };
}

let n = 0;
/** Crée un compte et renvoie ses jetons. */
export async function signup(call: ReturnType<typeof client>, name = 'Agent') {
  n += 1;
  const phone = `0197${String(100000 + n)}`;
  const r = await call('POST', '/auth/register', undefined, { phone, name, password: 'motdepasse1' });
  if (r.status !== 201) throw new Error(`register ${r.status} ${JSON.stringify(r.body)}`);
  return { phone, token: r.body.accessToken as string, refresh: r.body.refreshToken as string, id: r.body.user.id as string };
}
