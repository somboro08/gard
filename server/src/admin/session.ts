import { createHash, createHmac, timingSafeEqual } from 'node:crypto';

/** Comparaison en temps constant de deux chaînes de longueur quelconque. */
export function safeEqual(a: string, b: string): boolean {
  const ha = createHash('sha256').update(a).digest();
  const hb = createHash('sha256').update(b).digest();
  return timingSafeEqual(ha, hb);
}

const sign = (secret: string, data: string): string =>
  createHmac('sha256', `${secret}:garde-admin`).update(data).digest('base64url');

/** Jeton de session de la console : « charge.signature », signé avec le secret du serveur. */
export function signAdminToken(secret: string, user: string, ttlSeconds: number, now = Date.now()): string {
  const payload = Buffer.from(JSON.stringify({ u: user, exp: Math.floor(now / 1000) + ttlSeconds })).toString('base64url');
  return `${payload}.${sign(secret, payload)}`;
}

/** Nom de l'administrateur si le jeton est valide et non expiré, sinon null. */
export function verifyAdminToken(secret: string, token: string | undefined, now = Date.now()): string | null {
  if (!token) return null;
  const [payload, sig] = token.split('.');
  if (!payload || !sig || !safeEqual(sig, sign(secret, payload))) return null;
  try {
    const j = JSON.parse(Buffer.from(payload, 'base64url').toString('utf8')) as { u?: unknown; exp?: unknown };
    if (typeof j.u !== 'string' || typeof j.exp !== 'number' || j.exp * 1000 < now) return null;
    return j.u;
  } catch {
    return null;
  }
}

export function readCookie(header: string | undefined, name: string): string | undefined {
  for (const part of (header ?? '').split(';')) {
    const i = part.indexOf('=');
    if (i > 0 && part.slice(0, i).trim() === name) return part.slice(i + 1).trim();
  }
  return undefined;
}
