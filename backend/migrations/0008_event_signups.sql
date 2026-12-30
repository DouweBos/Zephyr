-- Zephyr Ride's sign-ups: who joined which event of the calendar, so every device shows "Signed up".
CREATE TABLE event_signups (
  user_id TEXT NOT NULL,
  event_id TEXT NOT NULL,
  signed_up_at INTEGER NOT NULL,
  PRIMARY KEY (user_id, event_id)
);
