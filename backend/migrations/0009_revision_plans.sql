-- The whole plan each revision left, so Undo puts back what one change touched by its revision, not weeks a client held.
ALTER TABLE plan_revisions ADD COLUMN plan TEXT;
