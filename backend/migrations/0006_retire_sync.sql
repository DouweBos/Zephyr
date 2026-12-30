-- The apps ask the planning routes now; the record sync's tables go with /api/sync.
DROP TABLE IF EXISTS settings;
DROP TABLE IF EXISTS plans;
DROP TABLE IF EXISTS completed_workouts;
DROP TABLE IF EXISTS strength_logs;

-- A deleted activity stays as a row, so a provider's next pull doesn't bring it back.
ALTER TABLE activities ADD COLUMN deleted INTEGER NOT NULL DEFAULT 0;
