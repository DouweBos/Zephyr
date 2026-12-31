-- Each rider's best effort on every Zephyr Ride segment, with its trace (seconds at each hundredth of the way) for the
-- ghost the ride replays; written as uploads are judged, the fastest kept.
CREATE TABLE segment_bests (
  user_id TEXT NOT NULL,
  segment_id TEXT NOT NULL,
  seconds REAL NOT NULL,
  ridden_at TEXT NOT NULL,
  activity_id TEXT NOT NULL,
  erg INTEGER NOT NULL DEFAULT 0,
  name TEXT NOT NULL,
  trace TEXT NOT NULL,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (user_id, segment_id)
);
CREATE INDEX segment_bests_by_segment ON segment_bests (segment_id, seconds);
