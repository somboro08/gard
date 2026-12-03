import assert from 'node:assert/strict';
import { generateKeyPairSync, sign } from 'node:crypto';
import { after, before, describe, it } from 'node:test';
import { runDueCheck } from '../src/due-watcher.js';
import { enrollMessage, pickupMessage, pushMessage } from '../src/pickup.js';
import { client, type Ctx, FakePush, signup, start } from './helpers.js';

let ctx: Ctx;
let call: ReturnType<typeof client>;
const push = new FakePush();

before(async () => {
  ctx = await start({ push });
  call = client(ctx.app);
});
after(async () => ctx.close());

function phoneKey() {
  const { publicKey, privateKey } = generateKeyPairSync('ed25519');
  const pub = (publicKey.export({ format: 'der', type: 'spki' }) as Buffer).subarray(12).toString('base64url');
  return { pub, sign: (m: string) => sign(null, Buffer.from(m), privateKey).toString('base64url') };
}
const nonce = () => Buffer.from(Array.from({ length: 16 }, () => Math.floor(Math.random() * 256))).toString('base64url');
const tok = (s: string) => `${s}-`.padEnd(40, 'x');

/** Un centre avec un propriétaire (téléphone T_OWNER) et un agent (T_AGENT), un véhicule déposé. */
async function world(opts: { secured?: boolean } = {}) {
  const owner = await signup(call, 'Awa');
  const agent = await signup(call, 'Koffi');
  const T_OWNER = tok(`owner${owner.id.slice(0, 6)}`);
  const T_AGENT = tok(`agent${agent.id.slice(0, 6)}`);
  const c = (await call('POST', '/centers', owner.token, { name: 'Parking Test', guardHours: 24, tariff: { moto: 0 } })).body.center;
  await call('POST', `/centers/${c.id}/members`, owner.token, { phone: agent.phone, role: 'agent' });
  assert.equal((await call('POST', '/devices', owner.token, { token: T_OWNER })).status, 204);
  assert.equal((await call('POST', '/devices', agent.token, { token: T_AGENT })).status, 204);
  const v = (await call('POST', `/centers/${c.id}/vehicles`, agent.token, { type: 'moto', plate: 'AB 1234 RB', ownerName: 'Client' })).body.vehicle;
  await ctx.app.notifier.flush();
  const key = phoneKey();
  if (opts.secured) {
    const n = nonce();
    const r = await call('POST', `/vehicles/${v.id}/owner-key`, agent.token, { ownerKey: key.pub, nonce: n, sig: key.sign(enrollMessage(v.id, n)) });
    assert.equal(r.status, 200);
  }
  const T_CLIENT = tok(`client${v.id.slice(0, 6)}`);
  return { owner, agent, c, v, key, T_OWNER, T_AGENT, T_CLIENT };
}
async function subscribe(w: Awaited<ReturnType<typeof world>>) {
  const r = await call('POST', `/public/vehicles/${w.v.id}/push`, undefined, {
    token: w.T_CLIENT, sig: w.key.sign(pushMessage(w.v.id, w.T_CLIENT)),
  });
  assert.equal(r.status, 204, JSON.stringify(r.body));
}

describe('appareils', () => {
  it('enregistre, déplace entre comptes et retire un jeton', async () => {
    const a = await signup(call);
    const b = await signup(call);
    const t = tok('shared');
    assert.equal((await call('POST', '/devices', a.token, { token: t })).status, 204);
    assert.equal((await call('POST', '/devices', b.token, { token: t })).status, 204); // téléphone partagé
    const row = await ctx.db.query('SELECT user_id FROM devices WHERE token = $1', [t]);
    assert.equal(row.rows[0].user_id, b.id);
    assert.equal((await call('POST', '/devices/unregister', a.token, { token: t })).status, 204); // pas le sien : sans effet
    assert.equal((await ctx.db.query('SELECT 1 FROM devices WHERE token = $1', [t])).rowCount, 1);
    assert.equal((await call('POST', '/devices/unregister', b.token, { token: t })).status, 204);
    assert.equal((await ctx.db.query('SELECT 1 FROM devices WHERE token = $1', [t])).rowCount, 0);
    assert.equal((await call('POST', '/devices', undefined, { token: t })).status, 401);
    assert.equal((await call('POST', '/devices', a.token, { token: 'court' })).status, 400);
  });
});

describe('notifications aux membres', () => {
  it("un dépôt prévient les autres membres, pas l'agent qui l'a fait", async () => {
    push.sent = [];
    const w = await world();
    assert.ok(push.titlesFor(w.T_OWNER).some((t) => t.startsWith('Nouveau dépôt')));
    assert.deepEqual(push.titlesFor(w.T_AGENT), []);
    const body = push.sent.find((s) => s.tokens.includes(w.T_OWNER))!.msg;
    assert.match(body.body, /Moto AB 1234 RB/);
    assert.equal(body.data?.type, 'deposit');
    assert.equal(body.data?.vehicleId, w.v.id);
  });

  it('une remise prévient les autres membres et le client abonné', async () => {
    const w = await world({ secured: true });
    await subscribe(w);
    push.sent = [];
    const n = nonce();
    const r = await call('POST', `/vehicles/${w.v.id}/collect`, w.agent.token, {
      pickupCheck: 'exact', ticketVerified: false, pickupMethod: 'key',
      proof: { nonce: n, sig: w.key.sign(pickupMessage(w.v.id, n)) },
    });
    assert.equal(r.status, 200);
    await ctx.app.notifier.flush();
    assert.deepEqual(push.titlesFor(w.T_OWNER), ['Véhicule remis · Parking Test']);
    assert.deepEqual(push.titlesFor(w.T_CLIENT), ['Véhicule récupéré']);
    assert.deepEqual(push.titlesFor(w.T_AGENT), []);
  });

  it('remise SANS la clé d\'un véhicule sécurisé : alerte au propriétaire et au client', async () => {
    const w = await world({ secured: true });
    await subscribe(w);
    push.sent = [];
    const r = await call('POST', `/vehicles/${w.v.id}/collect`, w.agent.token, { pickupCheck: 'exact', ticketVerified: true });
    assert.equal(r.status, 200);
    await ctx.app.notifier.flush();
    assert.match(push.titlesFor(w.T_OWNER)[0] ?? '', /Remise sans la clé du client/);
    assert.deepEqual(push.titlesFor(w.T_CLIENT), ['Alerte sécurité']);
    const log = await ctx.db.query(`SELECT details FROM audit_log WHERE action = 'vehicle.collect' AND entity_id = $1`, [w.v.id]);
    assert.equal(log.rows[0].details.secured, true);
  });

  it('un jeton mort est supprimé après envoi', async () => {
    const w = await world();
    push.dead.add(w.T_OWNER);
    const v2 = await call('POST', `/centers/${w.c.id}/vehicles`, w.agent.token, { type: 'velo', ownerName: 'X' });
    assert.equal(v2.status, 201);
    await ctx.app.notifier.flush();
    assert.equal((await ctx.db.query('SELECT 1 FROM devices WHERE token = $1', [w.T_OWNER])).rowCount, 0);
    push.dead.clear();
  });
});

describe('abonnement du client et contrôle de la clé', () => {
  it("l'abonnement exige la signature de la clé enrôlée (sinon 404 uniforme)", async () => {
    const w = await world({ secured: true });
    const ok = await call('POST', `/public/vehicles/${w.v.id}/push`, undefined, { token: w.T_CLIENT, sig: w.key.sign(pushMessage(w.v.id, w.T_CLIENT)) });
    assert.equal(ok.status, 204);
    const thief = phoneKey();
    const bad = await call('POST', `/public/vehicles/${w.v.id}/push`, undefined, { token: tok('thief'), sig: thief.sign(pushMessage(w.v.id, tok('thief'))) });
    assert.equal(bad.status, 404);
    // Une signature d'enrôlement ne vaut pas abonnement.
    const n = nonce();
    const wrongKind = await call('POST', `/public/vehicles/${w.v.id}/push`, undefined, { token: tok('t2'), sig: w.key.sign(enrollMessage(w.v.id, n)) });
    assert.equal(wrongKind.status, 404);
    const unknown = await call('POST', `/public/vehicles/11111111-1111-4111-8111-111111111111/push`, undefined, { token: w.T_CLIENT, sig: w.key.sign('x') });
    assert.equal(unknown.status, 404);
    const unsecured = await world();
    const noKey = await call('POST', `/public/vehicles/${unsecured.v.id}/push`, undefined, { token: tok('t3'), sig: w.key.sign('x') });
    assert.equal(noKey.status, 404);
  });

  it('le client peut contrôler la clé enregistrée pour son véhicule', async () => {
    const w = await world({ secured: true });
    const r = await call('GET', `/public/vehicles/${w.v.id}/key`);
    assert.equal(r.status, 200);
    assert.equal(r.body.ownerKey, w.key.pub);
    assert.equal(r.body.collected, false);
    assert.equal((await call('GET', '/public/vehicles/11111111-1111-4111-8111-111111111111/key')).status, 404);
    assert.equal((await call('GET', '/public/vehicles/pas-un-uuid/key')).status, 400);
  });
});

describe("rappels d'échéance pour les clients", () => {
  it('« bientôt » puis « dépassé », une seule fois chacun, seulement si un client est abonné', async () => {
    const w = await world({ secured: true });
    const lone = await world({ secured: true }); // sans abonné : rien à envoyer
    await subscribe(w);
    push.sent = [];
    const now = new Date();

    // Échéance dans 20 minutes → rappel « bientôt ».
    await ctx.db.query(`UPDATE vehicles SET due_at = $2 WHERE id = ANY($1::uuid[])`, [[w.v.id, lone.v.id], new Date(now.getTime() + 20 * 60_000)]);
    assert.deepEqual(await runDueCheck(ctx.db, ctx.app.notifier, now), { soon: 1, overdue: 0 });
    assert.deepEqual(await runDueCheck(ctx.db, ctx.app.notifier, now), { soon: 0, overdue: 0 });
    await ctx.app.notifier.flush();
    assert.deepEqual(push.titlesFor(w.T_CLIENT), ['Échéance proche']);

    // 25 minutes plus tard : dépassé.
    const later = new Date(now.getTime() + 25 * 60_000);
    assert.deepEqual(await runDueCheck(ctx.db, ctx.app.notifier, later), { soon: 0, overdue: 1 });
    assert.deepEqual(await runDueCheck(ctx.db, ctx.app.notifier, later), { soon: 0, overdue: 0 });
    await ctx.app.notifier.flush();
    assert.deepEqual(push.titlesFor(w.T_CLIENT), ['Échéance proche', 'Délai de garde dépassé']);
    assert.equal((await ctx.db.query('SELECT overdue_notified_at FROM vehicles WHERE id = $1', [lone.v.id])).rows[0].overdue_notified_at, null);
  });

  it('un véhicule remis ne déclenche plus de rappel', async () => {
    const w = await world({ secured: true });
    await subscribe(w);
    await call('POST', `/vehicles/${w.v.id}/collect`, w.agent.token, { pickupCheck: 'exact', ticketVerified: true });
    await ctx.db.query(`UPDATE vehicles SET due_at = now() - interval '1 hour' WHERE id = $1`, [w.v.id]);
    const r = await runDueCheck(ctx.db, ctx.app.notifier);
    assert.equal(r.overdue, 0);
  });
});

describe('réinitialisation de la clé et journal', () => {
  it('seul le propriétaire réinitialise ; motif obligatoire ; le client est prévenu puis détaché', async () => {
    const w = await world({ secured: true });
    await subscribe(w);
    const url = `/vehicles/${w.v.id}/owner-key/reset`;
    assert.equal((await call('POST', url, w.agent.token, { reason: 'téléphone perdu' })).status, 403);
    assert.equal((await call('POST', url, w.owner.token, {})).status, 400);
    push.sent = [];
    const r = await call('POST', url, w.owner.token, { reason: 'Téléphone perdu, pièce d\'identité vérifiée' });
    assert.equal(r.status, 200, JSON.stringify(r.body));
    assert.equal(r.body.vehicle.ownerKey, null);
    assert.deepEqual(push.titlesFor(w.T_CLIENT), ['Clé réinitialisée']);
    assert.equal((await ctx.db.query('SELECT 1 FROM client_devices WHERE vehicle_id = $1', [w.v.id])).rowCount, 0);
    assert.equal((await call('POST', url, w.owner.token, { reason: 'encore' })).status, 409); // plus de clé
    // On peut enrôler une nouvelle clé.
    const k2 = phoneKey();
    const n = nonce();
    assert.equal((await call('POST', `/vehicles/${w.v.id}/owner-key`, w.agent.token, { ownerKey: k2.pub, nonce: n, sig: k2.sign(enrollMessage(w.v.id, n)) })).status, 200);
    // La réinitialisation apparaît dans le flux de synchro des autres appareils.
    const ch = await call('GET', `/centers/${w.c.id}/changes?since=1970-01-01T00:00:00Z`, w.owner.token);
    assert.equal(ch.body.vehicles.find((x: { id: string }) => x.id === w.v.id).ownerKey, k2.pub);
  });

  it('journal : réservé au propriétaire, filtres, pagination, compteur de remises sans clé', async () => {
    const w = await world({ secured: true });
    await call('POST', `/vehicles/${w.v.id}/collect`, w.agent.token, { pickupCheck: 'exact', ticketVerified: true }); // sans clé
    const base = `/centers/${w.c.id}/audit`;
    assert.equal((await call('GET', base, w.agent.token)).status, 403);
    assert.equal((await call('GET', base)).status, 401);

    const all = await call('GET', base, w.owner.token);
    assert.equal(all.status, 200);
    assert.ok(all.body.entries.length >= 2);
    assert.equal(all.body.riskyLast30Days, 1);

    const risky = await call('GET', `${base}?filter=risky`, w.owner.token);
    assert.equal(risky.body.entries.length, 1);
    const e = risky.body.entries[0];
    assert.equal(e.action, 'vehicle.collect');
    assert.equal(e.userName, 'Koffi');
    assert.equal(e.plate, 'AB 1234 RB');
    assert.equal(e.details.secured, true);

    const keys = await call('GET', `${base}?filter=keys`, w.owner.token);
    assert.deepEqual(keys.body.entries.map((x: { action: string }) => x.action), ['vehicle.enroll']);

    const page1 = await call('GET', `${base}?limit=1`, w.owner.token);
    assert.equal(page1.body.entries.length, 1);
    assert.ok(page1.body.nextBefore);
    const page2 = await call('GET', `${base}?limit=1&before=${page1.body.nextBefore}`, w.owner.token);
    assert.ok(page2.body.entries[0].id < page1.body.entries[0].id);
    assert.equal((await call('GET', `${base}?filter=nimporte`, w.owner.token)).status, 400);

    // Un autre centre ne voit rien (404 uniforme).
    const stranger = await signup(call);
    assert.equal((await call('GET', base, stranger.token)).status, 404);
  });
});
