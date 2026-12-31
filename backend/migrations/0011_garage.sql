-- The Garage's shop: what each rider bought with drops, kept for good (spec/engine/equipment.md).
CREATE TABLE garage_purchases (
  user_id TEXT NOT NULL,
  item_id TEXT NOT NULL,
  price INTEGER NOT NULL,
  bought_at INTEGER NOT NULL,
  PRIMARY KEY (user_id, item_id)
);
