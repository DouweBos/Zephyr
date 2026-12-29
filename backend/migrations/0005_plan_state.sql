-- The engine's whole plan (weeks, phases, targets, nudge notes) at the latest revision; plan_sessions stays the per-day read model.
CREATE TABLE plan_state (
  user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  revision INTEGER NOT NULL,
  plan TEXT NOT NULL,
  updated_at INTEGER NOT NULL
);
