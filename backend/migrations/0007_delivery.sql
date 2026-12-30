-- Sending workouts is the account's, not a device's: whether a replan sends what it changed, and per destination its
-- calendar toggle, what it last received (so a replan sends only what changed) and when.
CREATE TABLE delivery_settings (
  user_id TEXT PRIMARY KEY,
  auto_send INTEGER NOT NULL DEFAULT 1,
  past_rides_offered TEXT NOT NULL DEFAULT '[]',
  updated_at INTEGER NOT NULL
);

CREATE TABLE delivery_destinations (
  user_id TEXT NOT NULL,
  provider TEXT NOT NULL,
  calendar_on INTEGER NOT NULL DEFAULT 0,
  -- {sessionId: PlannedWorkout} as last sent, the coming week only.
  ledger TEXT NOT NULL DEFAULT '{}',
  -- The coming week as last put on the calendar, so an unchanged week isn't synced again.
  calendar_week TEXT,
  last_sent_at INTEGER,
  last_calendar_at INTEGER,
  PRIMARY KEY (user_id, provider)
);
