//! The web's world stream: `ride_core::world_stream`'s bookkeeping with the page's Web Workers in place of its thread
//! pool. The workers build the world and its tiles (`world.rs`); this side, on the main thread, decides which tiles
//! the camera wants, nearest first along the way it's going, applies what comes back within a frame budget, and drops
//! tiles left behind once their ground is covered.

use std::collections::{BTreeSet, HashSet, VecDeque};

use ride_core::meshes::TileKey;
use ride_core::meshes::tiles::Sight;
use ride_core::zwl;

#[cfg(test)]
#[path = "stream_tests.rs"]
mod tests;

/// Seconds of travel built ahead, up to `MAX_LEAD` metres (inside level 1's ring), as on the Mac.
const LEAD: f64 = 2.5;
const MAX_LEAD: f64 = 900.0;

pub struct WebStream {
    /// The world's far tiles and islands, from the worker that built it: all `wanted` needs of the world.
    sight: Sight,
    /// Built messages (the land cover, tiles) waiting for the frame budget to apply them.
    arrived: VecDeque<Vec<u8>>,
    sent: HashSet<TileKey>,
    building: HashSet<TileKey>,
    wanted: BTreeSet<TileKey>,
    last: Option<((f64, f64), f64)>,
    velocity: (f64, f64),
    pub error: Option<String>,
}

fn decode(bytes: &[u8]) -> Result<zwl::Message, String> {
    if bytes.len() < 5 {
        return Err("a short message".into());
    }
    zwl::decode(bytes[0], &bytes[5..], zwl::VERSION).map_err(|e| e.to_string())
}

impl WebStream {
    pub fn new(sight: Sight) -> Self {
        Self {
            sight,
            arrived: VecDeque::new(),
            sent: HashSet::new(),
            building: HashSet::new(),
            wanted: BTreeSet::new(),
            last: None,
            velocity: (0.0, 0.0),
            error: None,
        }
    }

    /// A worker's built message: the land cover, or a tile asked for by `plan`.
    pub fn arrived(&mut self, bytes: Vec<u8>) {
        self.arrived.push_back(bytes);
    }

    /// A tile a worker couldn't build: asked for again next `plan`.
    pub fn failed(&mut self, key: TileKey, error: String) {
        self.building.remove(&key);
        self.error = Some(error);
    }

    /// The share of the wanted tiles the scene has; 0 until a camera is in.
    pub fn progress(&self) -> f32 {
        if self.wanted.is_empty() {
            return 0.0;
        }
        self.wanted.iter().filter(|k| self.sent.contains(k)).count() as f32 / self.wanted.len() as f32
    }

    /// Hands `apply` what has arrived until `elapsed_ms` passes `budget_ms`, at least one message a call. A tile no
    /// longer wanted is dropped unapplied.
    pub fn apply(&mut self, budget_ms: f64, elapsed_ms: &dyn Fn() -> f64, apply: &mut dyn FnMut(zwl::Message)) {
        let mut applied = false;
        while !(applied && elapsed_ms() > budget_ms) {
            let Some(bytes) = self.arrived.pop_front() else { break };
            let message = match decode(&bytes) {
                Ok(m) => m,
                Err(e) => {
                    self.error = Some(e);
                    continue;
                }
            };
            if let zwl::Message::Tile(t) = &message {
                let key = TileKey::new(t.key.level as usize, t.key.x as i64, t.key.y as i64);
                self.building.remove(&key);
                if !self.wanted.contains(&key) {
                    continue;
                }
                self.sent.insert(key);
            }
            apply(message);
            applied = true;
        }
    }

    /// The tiles wanted round the camera at `at` (map x east, y north) at `now_s`, up to `free` of the missing ones
    /// to build now, nearest first along the way; the tiles left behind whose ground is covered go through `apply`.
    #[cfg(test)]
    pub fn plan(&mut self, at: (f64, f64), now_s: f64, free: usize, apply: &mut dyn FnMut(zwl::Message)) -> Vec<TileKey> {
        self.plan_toward(at, None, now_s, free, apply)
    }

    /// `plan`, also wanting the tiles round `beyond`, the far side of a gate the rider nears, as on the Mac.
    pub fn plan_toward(&mut self, (x, y): (f64, f64), beyond: Option<(f64, f64)>, now_s: f64, free: usize, apply: &mut dyn FnMut(zwl::Message)) -> Vec<TileKey> {
        self.track(x, y, now_s);
        let (mut rx, mut ry) = (self.velocity.0 * LEAD, self.velocity.1 * LEAD);
        let reach = rx.hypot(ry);
        if reach > MAX_LEAD {
            (rx, ry) = (rx * MAX_LEAD / reach, ry * MAX_LEAD / reach);
        }
        self.wanted = TileKey::wanted_ahead_among(&self.sight.in_sight(x, y), x, y, (x + rx, y + ry));
        if let Some((bx, by)) = beyond {
            self.wanted.extend(TileKey::wanted_among(&self.sight.in_sight(bx, by), bx, by));
        }
        let soon = (x + rx * 0.5, y + ry * 0.5);
        let distance = |k: &TileKey| {
            let c = k.center();
            (c.0 - soon.0).hypot(c.1 - soon.1)
        };
        let mut missing: Vec<TileKey> =
            self.wanted.iter().filter(|k| !self.sent.contains(k) && !self.building.contains(k)).copied().collect();
        missing.sort_by(|a, b| (a.level, distance(a)).partial_cmp(&(b.level, distance(b))).unwrap_or(std::cmp::Ordering::Equal));
        missing.truncate(free);
        self.building.extend(missing.iter().copied());
        let gone: Vec<TileKey> = self.sent.iter().filter(|k| k.can_drop(&self.wanted, &self.sent)).copied().collect();
        for key in gone {
            self.sent.remove(&key);
            apply(zwl::Message::TileRemove(zwl::TileKey { level: key.level as u8, x: key.x as i32, y: key.y as i32 }));
        }
        missing
    }

    /// The camera's speed over the ground, smoothed over half a second; a jump (a new ride, a restart) isn't speed.
    fn track(&mut self, x: f64, y: f64, now: f64) {
        if let Some(((lx, ly), then)) = self.last {
            let dt = now - then;
            if dt > 0.0 {
                if dt < 1.0 && (x - lx).hypot(y - ly) < 500.0 {
                    let k = (dt / 0.5).min(1.0);
                    self.velocity.0 += ((x - lx) / dt - self.velocity.0) * k;
                    self.velocity.1 += ((y - ly) / dt - self.velocity.1) * k;
                } else {
                    self.velocity = (0.0, 0.0);
                }
            }
        }
        self.last = Some(((x, y), now));
    }
}
