-- The rider's own workouts from the builder, synced like plans: last write wins, tombstones on delete.
CREATE TABLE custom_workouts (
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  id TEXT NOT NULL,
  payload TEXT,
  updated_at INTEGER NOT NULL,
  server_updated_at INTEGER NOT NULL,
  deleted INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (user_id, id)
);
CREATE INDEX custom_workouts_since ON custom_workouts (user_id, server_updated_at);
