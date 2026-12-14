-- Rapports d'erreurs envoyés par l'appli (regroupés : une ligne par erreur distincte, avec un compteur).
CREATE TABLE app_errors (
  fingerprint TEXT PRIMARY KEY,
  source      TEXT NOT NULL DEFAULT '',
  message     TEXT NOT NULL,
  stack       TEXT NOT NULL DEFAULT '',
  version     TEXT NOT NULL DEFAULT '',
  platform    TEXT NOT NULL DEFAULT '',
  count       INT  NOT NULL DEFAULT 1,
  first_seen  TIMESTAMPTZ NOT NULL DEFAULT now(),
  last_seen   TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX app_errors_last_seen_idx ON app_errors (last_seen DESC);
