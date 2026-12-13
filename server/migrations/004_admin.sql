-- Pilotage à distance : annonces, réglages de l'application, comptes suspendus, journal d'administration.

ALTER TABLE users
  ADD COLUMN disabled_at     TIMESTAMPTZ,
  ADD COLUMN disabled_reason TEXT NOT NULL DEFAULT '',
  ADD COLUMN last_login_at   TIMESTAMPTZ;

-- Réglages globaux (maintenance, version minimale, inscriptions…) : clé → valeur JSON.
CREATE TABLE app_settings (
  key        TEXT PRIMARY KEY,
  value      JSONB NOT NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Messages affichés à tous les utilisateurs dans l'application.
CREATE TABLE announcements (
  id           UUID PRIMARY KEY,
  title        TEXT NOT NULL,
  body         TEXT NOT NULL,
  style        TEXT NOT NULL DEFAULT 'card'  CHECK (style IN ('card', 'modal', 'sheet')),
  level        TEXT NOT NULL DEFAULT 'info'  CHECK (level IN ('info', 'success', 'warning', 'critical')),
  audience     TEXT NOT NULL DEFAULT 'all'   CHECK (audience IN ('all', 'accounts')),
  dismissible  BOOLEAN NOT NULL DEFAULT true,
  action_label TEXT NOT NULL DEFAULT '',
  action_url   TEXT NOT NULL DEFAULT '',
  starts_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  ends_at      TIMESTAMPTZ,
  active       BOOLEAN NOT NULL DEFAULT true,
  revision     INTEGER NOT NULL DEFAULT 1,   -- +1 à chaque modification : l'annonce réapparaît chez ceux qui l'avaient fermée
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Actions de l'administrateur (qui a changé quoi, depuis quelle adresse IP).
CREATE TABLE admin_log (
  id      BIGSERIAL PRIMARY KEY,
  at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  admin   TEXT NOT NULL,
  action  TEXT NOT NULL,
  target  TEXT NOT NULL DEFAULT '',
  details JSONB NOT NULL DEFAULT '{}'::jsonb,
  ip      TEXT NOT NULL DEFAULT ''
);
CREATE INDEX idx_admin_log_at ON admin_log(id DESC);
