import { randomInt } from 'node:crypto';
import type { FastifyPluginAsync, FastifyRequest } from 'fastify';
import { z } from 'zod';
import { adminHtml } from '../admin/ui.js';
import { readCookie, safeEqual, signAdminToken, verifyAdminToken } from '../admin/session.js';
import type { Config } from '../config.js';
import { hashPassword, uuid } from '../crypto.js';
import type { Db } from '../db.js';
import { conflict, notFound, unauthorized } from '../errors.js';
import type { Notifier } from '../notifier.js';
import { isValidVersion, type SettingsStore } from '../settings.js';
import { parse } from '../validate.js';

const COOKIE = 'garde_admin';
const SESSION_SECONDS = 8 * 3600;
const uid = z.string().uuid();

const loginBody = z.object({ username: z.string().max(100), password: z.string().max(300) });

const version = z.string().trim().max(20).refine(isValidVersion, 'Version invalide (ex. 1.2.0).');
const httpsUrl = z
  .string()
  .trim()
  .max(500)
  .refine((u) => u === '' || /^https:\/\/[^\s]+$/i.test(u), 'Adresse invalide (doit commencer par https://).');
const settingsBody = z
  .object({
    maintenanceOn: z.boolean(),
    maintenanceMessage: z.string().trim().min(1).max(400),
    minVersion: version,
    latestVersion: version,
    updateUrl: httpsUrl,
    signupsEnabled: z.boolean(),
    supportPhone: z
      .string()
      .trim()
      .refine((v) => v === '' || /^\+?\d{8,15}$/.test(v), 'Numéro invalide (ex. +22997000000, sans espaces).'),
    supportEmail: z
      .string()
      .trim()
      .max(120)
      .refine((v) => v === '' || /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(v), 'Adresse e-mail invalide.'),
  })
  .partial();

const date = z.string().datetime({ offset: true });
const announcementBody = z.object({
  title: z.string().trim().min(1, 'Titre obligatoire.').max(80),
  body: z.string().trim().min(1, 'Message obligatoire.').max(600),
  style: z.enum(['card', 'modal', 'sheet']).default('card'),
  level: z.enum(['info', 'success', 'warning', 'critical']).default('info'),
  audience: z.enum(['all', 'accounts']).default('all'),
  dismissible: z.boolean().default(true),
  actionLabel: z.string().trim().max(30).default(''),
  actionUrl: httpsUrl.default(''),
  startsAt: date.nullish(),
  endsAt: date.nullish(),
  active: z.boolean().default(true),
});

const broadcastBody = z.object({
  title: z.string().trim().min(1, 'Titre obligatoire.').max(60),
  body: z.string().trim().min(1, 'Message obligatoire.').max(240),
  audience: z.enum(['accounts', 'clients', 'all']).default('accounts'),
});

const esc = (q: string) => q.replace(/[\\%_]/g, (c) => `\\${c}`);
const iso = (d: unknown) => (d instanceof Date ? d.toISOString() : null);

const PASSWORD_ALPHABET = 'abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const tempPassword = () => Array.from({ length: 10 }, () => PASSWORD_ALPHABET[randomInt(PASSWORD_ALPHABET.length)]).join('');

/**
 * Console d'administration (/admin) : pilotage à distance de l'application.
 * Désactivée (404) tant que ADMIN_PASSWORD n'est pas défini. Session par cookie HttpOnly
 * SameSite=Strict + en-tête personnalisé exigé sur toute modification (anti-CSRF).
 */
export const adminRoutes =
  (db: Db, config: Config, settings: SettingsStore, notifier: Notifier): FastifyPluginAsync =>
  async (app) => {
    if (!config.adminPassword) return;

    const admin = (req: FastifyRequest): string => {
      const who = verifyAdminToken(config.jwtSecret, readCookie(req.headers.cookie, COOKIE));
      if (!who) throw unauthorized('Session administrateur expirée.');
      if (req.method !== 'GET' && req.headers['x-garde-admin'] !== '1') throw unauthorized('Requête refusée.');
      return who;
    };
    const log = (req: FastifyRequest, who: string, action: string, target = '', details: object = {}) =>
      db.query('INSERT INTO admin_log(admin, action, target, details, ip) VALUES ($1, $2, $3, $4::jsonb, $5)', [
        who,
        action,
        target,
        JSON.stringify(details),
        req.ip,
      ]);
    const revoke = (userId: string) =>
      db.query('UPDATE refresh_tokens SET revoked_at = now() WHERE user_id = $1 AND revoked_at IS NULL', [userId]);

    // ── Page ──
    app.get('/admin', async (_req, reply) => {
      const nonce = uuid().replace(/-/g, '');
      reply
        .header('content-type', 'text/html; charset=utf-8')
        .header('cache-control', 'no-store')
        .header('x-frame-options', 'DENY')
        .header('referrer-policy', 'no-referrer')
        .header('x-content-type-options', 'nosniff')
        .header(
          'content-security-policy',
          `default-src 'none'; script-src 'nonce-${nonce}'; style-src 'nonce-${nonce}'; style-src-attr 'unsafe-inline'; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'`,
        );
      return adminHtml(nonce);
    });

    // ── Session ──
    app.post('/admin/api/login', { config: { rateLimit: { max: 5, timeWindow: '1 minute' } } }, async (req, reply) => {
      const b = parse(loginBody, req.body);
      const ok = safeEqual(b.username, config.adminUser) && safeEqual(b.password, config.adminPassword);
      if (!ok) {
        await new Promise((r) => setTimeout(r, 500));
        await log(req, b.username.slice(0, 40) || '?', 'login.failed');
        throw unauthorized('Identifiant ou mot de passe incorrect.');
      }
      const token = signAdminToken(config.jwtSecret, config.adminUser, SESSION_SECONDS);
      reply.header(
        'set-cookie',
        `${COOKIE}=${token}; HttpOnly; SameSite=Strict; Path=/admin; Max-Age=${SESSION_SECONDS}${config.isProd ? '; Secure' : ''}`,
      );
      await log(req, config.adminUser, 'login');
      return { admin: config.adminUser };
    });

    app.post('/admin/api/logout', async (req, reply) => {
      reply.header('set-cookie', `${COOKIE}=; HttpOnly; SameSite=Strict; Path=/admin; Max-Age=0`);
      return reply.status(204).send();
    });

    app.get('/admin/api/me', async (req) => ({ admin: admin(req), pushEnabled: notifier.enabled }));

    // ── Tableau de bord ──
    app.get('/admin/api/stats', async (req) => {
      admin(req);
      const { rows } = await db.query(
        `SELECT
           (SELECT count(*) FROM users)::int AS users,
           (SELECT count(*) FROM users WHERE created_at > now() - interval '7 days')::int AS users7,
           (SELECT count(*) FROM users WHERE last_login_at > now() - interval '7 days')::int AS active7,
           (SELECT count(*) FROM users WHERE disabled_at IS NOT NULL)::int AS disabled,
           (SELECT count(*) FROM centers)::int AS centers,
           (SELECT count(*) FROM vehicles WHERE collected_at IS NULL)::int AS in_custody,
           (SELECT count(*) FROM vehicles WHERE collected_at IS NULL AND due_at < now())::int AS overdue,
           (SELECT count(*) FROM vehicles WHERE deposited_at > now() - interval '24 hours')::int AS deposits24,
           (SELECT count(*) FROM vehicles WHERE collected_at > now() - interval '24 hours')::int AS collected24,
           (SELECT coalesce(sum(amount), 0) FROM payments WHERE paid_at > now() - interval '7 days')::bigint AS revenue7,
           (SELECT count(*) FROM devices)::int AS devices,
           (SELECT count(DISTINCT token) FROM client_devices)::int AS client_devices,
           (SELECT count(DISTINCT family_id) FROM refresh_tokens WHERE revoked_at IS NULL AND expires_at > now())::int AS sessions,
           (SELECT count(*) FROM app_errors WHERE last_seen > now() - interval '24 hours')::int AS errors24`,
      );
      const series = await db.query(
        `SELECT to_char(d, 'YYYY-MM-DD') AS day,
                (SELECT count(*) FROM vehicles v WHERE v.deposited_at::date = d::date)::int AS deposits
           FROM generate_series(current_date - 13, current_date, interval '1 day') d ORDER BY d`,
      );
      const r = rows[0] as Record<string, unknown>;
      return {
        users: r.users,
        usersNew7: r.users7,
        usersActive7: r.active7,
        usersDisabled: r.disabled,
        centers: r.centers,
        inCustody: r.in_custody,
        overdue: r.overdue,
        deposits24: r.deposits24,
        collected24: r.collected24,
        revenue7: Number(r.revenue7),
        devices: r.devices,
        clientDevices: r.client_devices,
        sessions: r.sessions,
        errors24: r.errors24,
        pushEnabled: notifier.enabled,
        series: series.rows,
      };
    });

    // ── Utilisateurs ──
    app.get<{ Querystring: { q?: string; offset?: string } }>('/admin/api/users', async (req) => {
      admin(req);
      const q = esc((req.query.q ?? '').trim().slice(0, 60));
      const offset = Math.max(0, Number(req.query.offset) || 0);
      const { rows } = await db.query(
        `SELECT u.id, u.phone, u.name, u.created_at, u.last_login_at, u.disabled_at, u.disabled_reason,
                (SELECT count(*) FROM center_members m WHERE m.user_id = u.id)::int AS centers,
                (SELECT count(DISTINCT family_id) FROM refresh_tokens r
                   WHERE r.user_id = u.id AND r.revoked_at IS NULL AND r.expires_at > now())::int AS sessions
           FROM users u
          WHERE $1 = '' OR u.phone ILIKE '%' || $1 || '%' OR u.name ILIKE '%' || $1 || '%'
          ORDER BY u.created_at DESC LIMIT 50 OFFSET $2`,
        [q, offset],
      );
      return {
        users: rows.map((r) => ({
          id: r.id,
          phone: r.phone,
          name: r.name,
          createdAt: iso(r.created_at),
          lastLoginAt: iso(r.last_login_at),
          disabledAt: iso(r.disabled_at),
          disabledReason: r.disabled_reason,
          centers: r.centers,
          sessions: r.sessions,
        })),
        next: rows.length === 50 ? offset + 50 : null,
      };
    });

    app.post<{ Params: { id: string }; Body: unknown }>('/admin/api/users/:id/disable', async (req) => {
      const who = admin(req);
      parse(uid, req.params.id);
      const { reason } = parse(z.object({ reason: z.string().trim().min(3, 'Motif obligatoire.').max(200) }), req.body);
      const r = await db.query('UPDATE users SET disabled_at = now(), disabled_reason = $2 WHERE id = $1 RETURNING phone', [
        req.params.id,
        reason,
      ]);
      if (!r.rowCount) throw notFound('Utilisateur introuvable.');
      await revoke(req.params.id);
      await db.query('DELETE FROM devices WHERE user_id = $1', [req.params.id]);
      await log(req, who, 'user.disable', String(r.rows[0]?.phone), { reason });
      return { ok: true };
    });

    app.post<{ Params: { id: string } }>('/admin/api/users/:id/enable', async (req) => {
      const who = admin(req);
      parse(uid, req.params.id);
      const r = await db.query(
        "UPDATE users SET disabled_at = NULL, disabled_reason = '' WHERE id = $1 RETURNING phone",
        [req.params.id],
      );
      if (!r.rowCount) throw notFound('Utilisateur introuvable.');
      await log(req, who, 'user.enable', String(r.rows[0]?.phone));
      return { ok: true };
    });

    app.post<{ Params: { id: string } }>('/admin/api/users/:id/revoke-sessions', async (req) => {
      const who = admin(req);
      parse(uid, req.params.id);
      const r = await db.query('SELECT phone FROM users WHERE id = $1', [req.params.id]);
      if (!r.rowCount) throw notFound('Utilisateur introuvable.');
      await revoke(req.params.id);
      await log(req, who, 'user.revoke', String(r.rows[0]?.phone));
      return { ok: true };
    });

    // Aucun SMS de réinitialisation : le support fournit un mot de passe temporaire (affiché une seule fois).
    app.post<{ Params: { id: string } }>('/admin/api/users/:id/reset-password', async (req) => {
      const who = admin(req);
      parse(uid, req.params.id);
      const password = tempPassword();
      const r = await db.query('UPDATE users SET password_hash = $2 WHERE id = $1 RETURNING phone', [
        req.params.id,
        await hashPassword(password),
      ]);
      if (!r.rowCount) throw notFound('Utilisateur introuvable.');
      await revoke(req.params.id);
      await log(req, who, 'user.resetpw', String(r.rows[0]?.phone));
      return { password };
    });

    // ── Centres ──
    app.get<{ Querystring: { q?: string } }>('/admin/api/centers', async (req) => {
      admin(req);
      const q = esc((req.query.q ?? '').trim().slice(0, 60));
      const { rows } = await db.query(
        `SELECT c.id, c.name, c.location, c.created_at,
                (SELECT string_agg(u.name, ', ') FROM center_members m JOIN users u ON u.id = m.user_id
                   WHERE m.center_id = c.id AND m.role = 'owner') AS owners,
                (SELECT count(*) FROM center_members m WHERE m.center_id = c.id)::int AS members,
                (SELECT count(*) FROM vehicles v WHERE v.center_id = c.id AND v.collected_at IS NULL)::int AS in_custody,
                (SELECT count(*) FROM vehicles v WHERE v.center_id = c.id)::int AS vehicles,
                (SELECT max(v.updated_at) FROM vehicles v WHERE v.center_id = c.id) AS last_activity
           FROM centers c
          WHERE $1 = '' OR c.name ILIKE '%' || $1 || '%' OR c.location ILIKE '%' || $1 || '%'
          ORDER BY c.created_at DESC LIMIT 100`,
        [q],
      );
      return {
        centers: rows.map((r) => ({
          id: r.id,
          name: r.name,
          location: r.location,
          owners: r.owners ?? '',
          members: r.members,
          inCustody: r.in_custody,
          vehicles: r.vehicles,
          createdAt: iso(r.created_at),
          lastActivity: iso(r.last_activity),
        })),
      };
    });

    // ── Annonces ──
    const announcementJson = (r: Record<string, unknown>) => ({
      id: r.id,
      title: r.title,
      body: r.body,
      style: r.style,
      level: r.level,
      audience: r.audience,
      dismissible: r.dismissible,
      actionLabel: r.action_label,
      actionUrl: r.action_url,
      startsAt: iso(r.starts_at),
      endsAt: iso(r.ends_at),
      active: r.active,
      revision: r.revision,
      createdAt: iso(r.created_at),
    });

    app.get('/admin/api/announcements', async (req) => {
      admin(req);
      const { rows } = await db.query('SELECT * FROM announcements ORDER BY created_at DESC LIMIT 100');
      return { announcements: rows.map(announcementJson) };
    });

    app.post('/admin/api/announcements', async (req, reply) => {
      const who = admin(req);
      const b = parse(announcementBody, req.body);
      if (b.endsAt && b.startsAt && b.endsAt <= b.startsAt) throw conflict('bad_dates', 'La fin doit suivre le début.');
      const id = uuid();
      const { rows } = await db.query(
        `INSERT INTO announcements(id, title, body, style, level, audience, dismissible, action_label, action_url, starts_at, ends_at, active)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, COALESCE($10::timestamptz, now()), $11::timestamptz, $12) RETURNING *`,
        [id, b.title, b.body, b.style, b.level, b.audience, b.dismissible, b.actionLabel, b.actionUrl, b.startsAt ?? null, b.endsAt ?? null, b.active],
      );
      await log(req, who, 'announcement.create', b.title, { id, style: b.style, audience: b.audience });
      return reply.status(201).send({ announcement: announcementJson(rows[0] as Record<string, unknown>) });
    });

    app.put<{ Params: { id: string } }>('/admin/api/announcements/:id', async (req) => {
      const who = admin(req);
      parse(uid, req.params.id);
      const b = parse(announcementBody, req.body);
      if (b.endsAt && b.startsAt && b.endsAt <= b.startsAt) throw conflict('bad_dates', 'La fin doit suivre le début.');
      const { rows } = await db.query(
        `UPDATE announcements SET title = $2, body = $3, style = $4, level = $5, audience = $6, dismissible = $7,
                action_label = $8, action_url = $9, starts_at = COALESCE($10::timestamptz, starts_at), ends_at = $11::timestamptz,
                active = $12, revision = revision + 1, updated_at = now()
          WHERE id = $1 RETURNING *`,
        [req.params.id, b.title, b.body, b.style, b.level, b.audience, b.dismissible, b.actionLabel, b.actionUrl, b.startsAt ?? null, b.endsAt ?? null, b.active],
      );
      if (!rows[0]) throw notFound('Annonce introuvable.');
      await log(req, who, 'announcement.update', b.title, { id: req.params.id });
      return { announcement: announcementJson(rows[0] as Record<string, unknown>) };
    });

    // Activer / désactiver sans rien réécrire.
    app.post<{ Params: { id: string } }>('/admin/api/announcements/:id/toggle', async (req) => {
      const who = admin(req);
      parse(uid, req.params.id);
      const { rows } = await db.query(
        `UPDATE announcements SET active = NOT active, revision = revision + 1, updated_at = now() WHERE id = $1 RETURNING *`,
        [req.params.id],
      );
      if (!rows[0]) throw notFound('Annonce introuvable.');
      await log(req, who, rows[0].active ? 'announcement.on' : 'announcement.off', String(rows[0].title));
      return { announcement: announcementJson(rows[0] as Record<string, unknown>) };
    });

    app.delete<{ Params: { id: string } }>('/admin/api/announcements/:id', async (req, reply) => {
      const who = admin(req);
      parse(uid, req.params.id);
      const r = await db.query('DELETE FROM announcements WHERE id = $1 RETURNING title', [req.params.id]);
      if (!r.rowCount) throw notFound('Annonce introuvable.');
      await log(req, who, 'announcement.delete', String(r.rows[0]?.title));
      return reply.status(204).send();
    });

    // ── Réglages ──
    app.get('/admin/api/settings', async (req) => {
      admin(req);
      return { settings: await settings.get() };
    });

    app.put('/admin/api/settings', async (req) => {
      const who = admin(req);
      const b = parse(settingsBody, req.body);
      const next = await settings.update(b);
      await log(req, who, 'settings.update', '', b);
      return { settings: next };
    });

    // ── Notification à tous ──
    app.post('/admin/api/broadcast', async (req) => {
      const who = admin(req);
      const b = parse(broadcastBody, req.body);
      if (!notifier.enabled) {
        throw conflict('push_disabled', 'Les notifications à distance ne sont pas configurées sur le serveur (Firebase).');
      }
      const sent = await notifier.broadcast(b.audience, { title: b.title, body: b.body });
      await log(req, who, 'broadcast', b.title, { audience: b.audience, ...sent });
      return sent;
    });

    // ── Erreurs remontées par l'appli ──
    app.get('/admin/api/errors', async (req) => {
      admin(req);
      const { rows } = await db.query(
        'SELECT fingerprint, source, message, stack, version, platform, count, first_seen, last_seen FROM app_errors ORDER BY last_seen DESC LIMIT 100',
      );
      return {
        errors: rows.map((r) => ({
          id: r.fingerprint,
          source: r.source,
          message: r.message,
          stack: r.stack,
          version: r.version,
          platform: r.platform,
          count: r.count,
          firstSeen: iso(r.first_seen),
          lastSeen: iso(r.last_seen),
        })),
      };
    });

    app.delete<{ Params: { id: string } }>('/admin/api/errors/:id', async (req, reply) => {
      const who = admin(req);
      const id = parse(z.string().regex(/^[0-9a-f]{64}$/), req.params.id);
      await db.query('DELETE FROM app_errors WHERE fingerprint = $1', [id]);
      await log(req, who, 'error.resolve', id.slice(0, 8));
      return reply.status(204).send();
    });

    // ── Journal ──
    app.get('/admin/api/log', async (req) => {
      admin(req);
      const { rows } = await db.query('SELECT id, at, admin, action, target, details, ip FROM admin_log ORDER BY id DESC LIMIT 200');
      return {
        entries: rows.map((r) => ({
          id: Number(r.id),
          at: iso(r.at),
          admin: r.admin,
          action: r.action,
          target: r.target,
          details: r.details,
          ip: r.ip,
        })),
      };
    });
  };
