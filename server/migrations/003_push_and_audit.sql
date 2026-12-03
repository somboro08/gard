-- Notifications push + journal d'audit consultable.

-- Téléphones des membres (agents / propriétaires) : jeton FCM par appareil.
CREATE TABLE devices (
  token        TEXT PRIMARY KEY,
  user_id      UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  platform     TEXT NOT NULL DEFAULT 'android',
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  last_seen_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_devices_user ON devices(user_id);

-- Téléphones des clients : abonnés à UN véhicule, prouvé par la clé enrôlée au dépôt
-- (pas de compte, pas de numéro de téléphone à vérifier).
CREATE TABLE client_devices (
  vehicle_id   UUID NOT NULL REFERENCES vehicles(id) ON DELETE CASCADE,
  token        TEXT NOT NULL,
  created_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  last_seen_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (vehicle_id, token)
);

-- Rappels d'échéance envoyés au client (une seule fois chacun).
ALTER TABLE vehicles
  ADD COLUMN soon_notified_at    TIMESTAMPTZ,
  ADD COLUMN overdue_notified_at TIMESTAMPTZ;
CREATE INDEX idx_vehicles_due_active ON vehicles(due_at) WHERE collected_at IS NULL;

CREATE INDEX idx_audit_center_action ON audit_log(center_id, action, id DESC);
