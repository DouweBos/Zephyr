-- Zephyr sync store. Plans are generated on-device; the server only keeps the latest copy of each record.
CREATE TABLE users (
  id TEXT PRIMARY KEY,
  created_at INTEGER NOT NULL
);

CREATE TABLE settings (
  user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  payload TEXT,
  updated_at INTEGER NOT NULL,
  server_updated_at INTEGER NOT NULL,
  deleted INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE plans (
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  id TEXT NOT NULL,
  payload TEXT,
  updated_at INTEGER NOT NULL,
  server_updated_at INTEGER NOT NULL,
  deleted INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (user_id, id)
);
CREATE INDEX plans_since ON plans (user_id, server_updated_at);

CREATE TABLE completed_workouts (
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  id TEXT NOT NULL,
  started_at TEXT,
  source TEXT,
  fit_key TEXT,
  payload TEXT,
  updated_at INTEGER NOT NULL,
  server_updated_at INTEGER NOT NULL,
  deleted INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (user_id, id)
);
CREATE INDEX completed_workouts_since ON completed_workouts (user_id, server_updated_at);

CREATE TABLE strength_logs (
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  id TEXT NOT NULL,
  performed_at TEXT,
  payload TEXT,
  updated_at INTEGER NOT NULL,
  server_updated_at INTEGER NOT NULL,
  deleted INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (user_id, id)
);
CREATE INDEX strength_logs_since ON strength_logs (user_id, server_updated_at);

CREATE TABLE provider_links (
  provider TEXT NOT NULL,
  external_user_id TEXT NOT NULL,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  connected_at INTEGER NOT NULL,
  PRIMARY KEY (provider, external_user_id)
);
CREATE INDEX provider_links_user ON provider_links (user_id, provider);

CREATE TABLE provider_activities (
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  provider TEXT NOT NULL,
  external_id TEXT NOT NULL,
  payload TEXT NOT NULL,
  received_at INTEGER NOT NULL,
  PRIMARY KEY (user_id, provider, external_id)
);
