import assert from 'node:assert/strict';
import { Script } from 'node:vm';
import { after, before, describe, it } from 'node:test';
import { buildApp } from '../src/app.js';
import { loadConfig } from '../src/config.js';
import { createDb } from '../src/db.js';
import { client, type Ctx, DATABASE_URL, FakePush, signup, start } from './helpers.js';

let ctx: Ctx;
let call: ReturnType<typeof client>;
const push = new FakePush();
let cookie = '';

before(async () => {
  ctx = await start({ push });
  call = client(ctx.app);
  const r = await ctx.app.inject({
    method: 'POST',
    url: '/admin/api/login',
    headers: { 'x-garde-admin': '1' },
    payload: { username: 'boss', password: 'admin-pass-for-tests' },
  });
  assert.equal(r.statusCode, 200);
  cookie = String(r.headers['set-cookie']).split(';')[0] ?? '';
});
after(async () => ctx.close());

async function adm(method: 'GET' | 'POST' | 'PUT' | 'DELETE', url: string, body?: unknown, opts: { csrf?: boolean; cookie?: string } = {}) {
  const r = await ctx.app.inject({
    method,
    url: `/admin/api${url}`,
    headers: {
      cookie: opts.cookie ?? cookie,
      ...(opts.csrf === false ? {} : { 'x-garde-admin': '1' }),
    },
    ...(body === undefined ? {} : { payload: body as object }),
  });
  return { status: r.statusCode, body: r.body ? JSON.parse(r.body) : null };
}

describe('console admin', () => {
  it('est désactivée sans mot de passe', async () => {
    const db = createDb(DATABASE_URL);
    const app = await buildApp({ config: loadConfig({ DATABASE_URL, JWT_SECRET: 'x'.repeat(40) }), db, rateLimit: false });
    assert.equal((await app.inject({ method: 'GET', url: '/admin' })).statusCode, 404);
    await app.close();
    await db.end();
  });

  it('sert la page avec une CSP stricte', async () => {
    const r = await ctx.app.inject({ method: 'GET', url: '/admin' });
    assert.equal(r.statusCode, 200);
    assert.match(String(r.headers['content-security-policy']), /frame-ancestors 'none'/);
    assert.match(r.body, /Administration/);
  });

  it('le script de la page est du JavaScript valide', async () => {
    const r = await ctx.app.inject({ method: 'GET', url: '/admin' });
    const js = /<script[^>]*>([\s\S]*)<\/script>/.exec(r.body)?.[1] ?? '';
    assert.ok(js.length > 1000);
    assert.doesNotThrow(() => new Script(js));
  });

  it('refuse sans session, mauvais mot de passe, ou sans en-tête anti-CSRF', async () => {
    assert.equal((await adm('GET', '/stats', undefined, { cookie: '' })).status, 401);
    assert.equal((await adm('GET', '/stats', undefined, { cookie: 'garde_admin=forge.forge' })).status, 401);
    const bad = await ctx.app.inject({ method: 'POST', url: '/admin/api/login', payload: { username: 'boss', password: 'nope' } });
    assert.equal(bad.statusCode, 401);
    assert.equal((await adm('PUT', '/settings', { signupsEnabled: false }, { csrf: false })).status, 401);
    assert.equal((await adm('GET', '/me')).status, 200);
  });

  it('affiche les statistiques', async () => {
    await signup(call, 'Stat');
    const r = await adm('GET', '/stats');
    assert.equal(r.status, 200);
    assert.ok(r.body.users >= 1);
    assert.equal(r.body.series.length, 14);
    assert.equal(r.body.pushEnabled, true);
  });

  it('suspend un compte : connexion et rafraîchissement refusés, puis réactivation', async () => {
    const u = await signup(call, 'Suspect');
    const found = await adm('GET', `/users?q=${u.phone}`);
    assert.equal(found.body.users.length, 1);
    assert.equal((await adm('POST', `/users/${u.id}/disable`, { reason: 'x' })).status, 400);
    assert.equal((await adm('POST', `/users/${u.id}/disable`, { reason: 'Fraude suspectée' })).status, 200);
    const login = await call('POST', '/auth/login', undefined, { phone: u.phone, password: 'motdepasse1' });
    assert.equal(login.status, 403);
    assert.equal((await call('POST', '/auth/refresh', undefined, { refreshToken: u.refresh })).status, 401);
    assert.equal((await adm('POST', `/users/${u.id}/enable`)).status, 200);
    assert.equal((await call('POST', '/auth/login', undefined, { phone: u.phone, password: 'motdepasse1' })).status, 200);
  });

  it('réinitialise un mot de passe et ferme les sessions', async () => {
    const u = await signup(call, 'Oublie');
    const r = await adm('POST', `/users/${u.id}/reset-password`);
    assert.equal(r.status, 200);
    assert.equal(r.body.password.length, 10);
    assert.equal((await call('POST', '/auth/refresh', undefined, { refreshToken: u.refresh })).status, 401);
    assert.equal((await call('POST', '/auth/login', undefined, { phone: u.phone, password: 'motdepasse1' })).status, 401);
    assert.equal((await call('POST', '/auth/login', undefined, { phone: u.phone, password: r.body.password })).status, 200);
  });

  it('publie des annonces visibles dans /app/config, filtrées par date et état', async () => {
    const bad = await adm('POST', '/announcements', { title: 'T', body: 'B', actionUrl: 'http://pas-https.example' });
    assert.equal(bad.status, 400);
    const a = await adm('POST', '/announcements', { title: 'Bienvenue', body: 'Message à tous', style: 'modal', level: 'warning' });
    assert.equal(a.status, 201);
    const future = await adm('POST', '/announcements', { title: 'Bientôt', body: 'Plus tard', startsAt: new Date(Date.now() + 3600_000).toISOString() });
    assert.equal(future.status, 201);
    const cfg = await call('GET', '/app/config');
    assert.equal(cfg.status, 200);
    const titles = cfg.body.announcements.map((x: { title: string }) => x.title);
    assert.ok(titles.includes('Bienvenue'));
    assert.ok(!titles.includes('Bientôt'));
    const id = a.body.announcement.id;
    const edit = await adm('PUT', `/announcements/${id}`, { title: 'Bienvenue 2', body: 'Message à tous', style: 'modal' });
    assert.equal(edit.body.announcement.revision, 2);
    await adm('POST', `/announcements/${id}/toggle`);
    const cfg2 = await call('GET', '/app/config');
    assert.ok(!cfg2.body.announcements.some((x: { id: string }) => x.id === id));
    assert.equal((await adm('DELETE', `/announcements/${id}`)).status, 204);
  });

  it('ferme les inscriptions', async () => {
    assert.equal((await adm('PUT', '/settings', { signupsEnabled: false })).status, 200);
    const r = await call('POST', '/auth/register', undefined, { phone: '0197999999', name: 'Nouveau', password: 'motdepasse1' });
    assert.equal(r.status, 403);
    assert.equal((await call('GET', '/app/config')).body.signupsEnabled, false);
    await adm('PUT', '/settings', { signupsEnabled: true });
  });

  it('valide les réglages', async () => {
    assert.equal((await adm('PUT', '/settings', { minVersion: 'abc' })).status, 400);
    assert.equal((await adm('PUT', '/settings', { updateUrl: 'javascript:alert(1)' })).status, 400);
    const ok = await adm('PUT', '/settings', { minVersion: '1.2.0', latestVersion: '1.3.0', updateUrl: 'https://exemple.bj/garde.apk' });
    assert.equal(ok.status, 200);
    const cfg = (await call('GET', '/app/config')).body;
    assert.equal(cfg.minVersion, '1.2.0');
    assert.equal(cfg.updateUrl, 'https://exemple.bj/garde.apk');
    await adm('PUT', '/settings', { minVersion: '', latestVersion: '', updateUrl: '' });
  });

  it('maintenance : API bloquée en 503, mais santé, config et console restent accessibles', async () => {
    const u = await signup(call, 'Maint');
    await adm('PUT', '/settings', { maintenanceOn: true, maintenanceMessage: 'Retour à 18 h.' });
    const blocked = await call('GET', '/centers', u.token);
    assert.equal(blocked.status, 503);
    assert.equal(blocked.body.error, 'maintenance');
    assert.equal((await call('GET', '/health')).status, 200);
    const cfg = await call('GET', '/app/config');
    assert.equal(cfg.body.maintenance.on, true);
    assert.equal(cfg.body.maintenance.message, 'Retour à 18 h.');
    assert.equal((await adm('GET', '/stats')).status, 200);
    await adm('PUT', '/settings', { maintenanceOn: false });
    assert.equal((await call('GET', '/centers', u.token)).status, 200);
  });

  it('envoie une notification à tous les appareils et nettoie les jetons morts', async () => {
    const u = await signup(call, 'Notifie');
    const live = 'live-'.padEnd(40, 'a');
    const dead = 'dead-'.padEnd(40, 'b');
    await call('POST', '/devices', u.token, { token: live });
    await call('POST', '/devices', u.token, { token: dead });
    push.dead.add(dead);
    const r = await adm('POST', '/broadcast', { title: 'Info', body: 'Mise à jour dispo', audience: 'accounts' });
    assert.equal(r.status, 200);
    assert.ok(r.body.accounts >= 2);
    assert.deepEqual(push.titlesFor(live), ['Info']);
    const left = await ctx.db.query('SELECT token FROM devices WHERE token = $1', [dead]);
    assert.equal(left.rowCount, 0);
  });

  it('publie le numéro de support', async () => {
    assert.equal((await adm('PUT', '/settings', { supportPhone: '97 00' })).status, 400);
    assert.equal((await adm('PUT', '/settings', { supportPhone: '+22997000000', supportEmail: 'aide@exemple.bj' })).status, 200);
    const cfg = (await call('GET', '/app/config')).body;
    assert.equal(cfg.supportPhone, '+22997000000');
    assert.equal(cfg.supportEmail, 'aide@exemple.bj');
  });

  it('regroupe les erreurs remontées par l\'appli, masque les numéros, et les liste dans la console', async () => {
    const body = { message: 'Échec pour 0197123456 : boom', stack: 'at x', source: 'sync', version: '1.0.0', platform: 'android' };
    assert.equal((await call('POST', '/app/errors', undefined, body)).status, 204);
    assert.equal((await call('POST', '/app/errors', undefined, body)).status, 204);
    assert.equal((await call('POST', '/app/errors', undefined, { message: '' })).status, 400);
    const r = await adm('GET', '/errors');
    assert.equal(r.status, 200);
    const e = r.body.errors.find((x: { source: string }) => x.source === 'sync');
    assert.equal(e.count, 2);
    assert.ok(!e.message.includes('0197123456'));
    assert.equal((await adm('GET', '/stats')).body.errors24 >= 1, true);
    assert.equal((await adm('DELETE', `/errors/${e.id}`)).status, 204);
    assert.equal((await adm('GET', '/errors')).body.errors.some((x: { id: string }) => x.id === e.id), false);
  });

  it('journalise les actions', async () => {
    const r = await adm('GET', '/log');
    const actions = r.body.entries.map((e: { action: string }) => e.action);
    for (const a of ['login', 'user.disable', 'user.resetpw', 'announcement.create', 'settings.update', 'broadcast']) {
      assert.ok(actions.includes(a), `action manquante : ${a}`);
    }
  });
});
