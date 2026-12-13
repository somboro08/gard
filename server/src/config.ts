export interface Config {
  port: number;
  host: string;
  databaseUrl: string;
  jwtSecret: string;
  accessTtlSeconds: number;
  refreshTtlDays: number;
  corsOrigin: string | boolean;
  isProd: boolean;
  /** Compte de service Firebase (JSON ou base64) : sans lui, pas de notifications push. */
  firebaseServiceAccount: string;
  /** Fuseau d'affichage des heures dans les notifications. */
  displayTimeZone: string;
  /** Console d'administration (/admin) : identifiants. Sans mot de passe, la console est désactivée. */
  adminUser: string;
  adminPassword: string;
}

export function loadConfig(env: NodeJS.ProcessEnv = process.env): Config {
  const isProd = env.NODE_ENV === 'production';
  const jwtSecret = env.JWT_SECRET ?? '';
  if (isProd && jwtSecret.length < 32) {
    throw new Error('JWT_SECRET doit contenir au moins 32 caractères en production.');
  }
  const adminPassword = env.ADMIN_PASSWORD ?? '';
  if (isProd && adminPassword && adminPassword.length < 12) {
    throw new Error('ADMIN_PASSWORD doit contenir au moins 12 caractères en production.');
  }
  const databaseUrl = env.DATABASE_URL ?? '';
  if (!databaseUrl) throw new Error('DATABASE_URL est obligatoire.');
  return {
    port: Number(env.PORT ?? 3000),
    host: env.HOST ?? '0.0.0.0',
    databaseUrl,
    jwtSecret: jwtSecret || 'dev-only-secret-change-me-dev-only-secret',
    accessTtlSeconds: Number(env.ACCESS_TTL_SECONDS ?? 15 * 60),
    refreshTtlDays: Number(env.REFRESH_TTL_DAYS ?? 30),
    // Une app mobile n'a pas besoin de CORS ; on ne l'ouvre que si demandé.
    corsOrigin: env.CORS_ORIGIN ? env.CORS_ORIGIN : false,
    isProd,
    firebaseServiceAccount: env.FIREBASE_SERVICE_ACCOUNT ?? '',
    displayTimeZone: env.DISPLAY_TIMEZONE ?? 'Africa/Porto-Novo',
    adminUser: env.ADMIN_USER?.trim() || 'admin',
    adminPassword,
  };
}
