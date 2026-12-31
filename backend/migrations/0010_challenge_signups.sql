-- Zephyr Ride's community challenges: who joined which, so the participant count includes real riders and the server
-- awards completion to those who took part.
CREATE TABLE challenge_signups (
  user_id TEXT NOT NULL,
  challenge_id TEXT NOT NULL,
  joined_at INTEGER NOT NULL,
  PRIMARY KEY (user_id, challenge_id)
);
CREATE INDEX challenge_signups_challenge ON challenge_signups (challenge_id);
