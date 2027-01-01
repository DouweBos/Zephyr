//! The world built as the camera goes, off the render thread: the island once (from its `WorldSource`), then its
//! land cover, then the tiles round the camera and along the way it's going, nearest first, and removals
//! for those left behind once whatever replaces their ground is in. A port of the app's `WorldLinkStreamer`.

use std::collections::{BTreeSet, HashSet, VecDeque};
use std::sync::mpsc::{channel, Receiver, Sender};
use std::sync::{Arc, Condvar, Mutex};
use std::thread::JoinHandle;
use std::time::{Duration, Instant};

use meshes::{link, TileKey, World};

use crate::world_source::WorldSource;

#[cfg(test)]
#[path = "world_stream_tests.rs"]
mod tests;

/// Level 0 tiles may build beyond the pool's share, this many at a time, so the far rings never hold up the road.
const NEAR_BUILDS: usize = 4;

enum Job {
    World(WorldSource),
    Tile(Arc<World>, TileKey),
}

enum Done {
    World(Result<(Arc<World>, Vec<zwl::Message>), String>),
    Tile(TileKey, Result<zwl::Message, String>),
}

struct Queue {
    jobs: VecDeque<Job>,
    stop: bool,
}

struct Pool {
    queue: Mutex<Queue>,
    wake: Condvar,
}

/// Level 0's lead ahead (`TileKey::lead`) at a draw distance: the cover it's built for reaches that much less far.
pub(crate) fn lead(velocity: (f64, f64), facing: Option<(f64, f64)>, draw_distance: f64) -> (f64, f64) {
    let (x, y) = TileKey::lead(velocity, facing);
    (x * draw_distance, y * draw_distance)
}

pub struct WorldStream {
    pool: Arc<Pool>,
    workers: Vec<JoinHandle<()>>,
    done: Receiver<Done>,
    max_builds: usize,
    world: Option<Arc<World>>,
    /// The land cover, then tiles, waiting for the frame budget to apply them.
    arrived: VecDeque<zwl::Message>,
    /// Tiles the scene has, and those building or arrived but not yet applied.
    sent: HashSet<TileKey>,
    building: HashSet<TileKey>,
    wanted: BTreeSet<TileKey>,
    last: Option<((f64, f64), Instant)>,
    velocity: (f64, f64),
    /// Where the camera looks over the ground (a unit vector), for the lead while it stands.
    facing: Option<(f64, f64)>,
    /// The draw distance's share of full (`DrawDistance`): the lead ahead shortens with it.
    pub draw_distance: f64,
    /// Why the world couldn't be built, if it couldn't.
    pub error: Option<String>,
    /// The ways through Summit Isle's gates, once the world is in.
    ways: Option<Vec<meshes::place::portals::Way>>,
    /// Whether the world's tunnels have gone to the scene.
    tunnels_sent: bool,
}

fn decode(bytes: &[u8]) -> Result<zwl::Message, String> {
    zwl::decode(bytes[0], &bytes[5..], zwl::VERSION).map_err(|e| e.to_string())
}

fn run(job: Job) -> Done {
    match job {
        Job::World(source) => Done::World(source.world().and_then(|w| {
            // The world riders' routes and laps build beside the tiles, ready by the time the ride starts.
            let riders = w.clone();
            let _ = std::thread::Builder::new().name("world-riders".into()).spawn(move || sim::world_riders::warm(&crate::world_riders::routes(&riders)));
            let intro = vec![decode(&link::land_cover(&meshes::land_cover::aeolia(&w)))?];
            Ok((w, intro))
        })),
        Job::Tile(w, key) => Done::Tile(key, decode(&link::tile(&meshes::tiles::build(key, &w)))),
    }
}

fn work(pool: Arc<Pool>, done: Sender<Done>) {
    loop {
        let job = {
            let mut q = pool.queue.lock().unwrap_or_else(|e| e.into_inner());
            loop {
                if q.stop {
                    return;
                }
                if let Some(job) = q.jobs.pop_front() {
                    break job;
                }
                q = pool.wake.wait(q).unwrap_or_else(|e| e.into_inner());
            }
        };
        if done.send(run(job)).is_err() {
            return;
        }
    }
}

impl WorldStream {
    /// Starts building `source`'s world on the pool; tiles follow once it's there and `update` knows the camera.
    pub fn new(source: WorldSource) -> Self {
        let cores = std::thread::available_parallelism().map_or(4, |n| n.get());
        let max_builds = cores.saturating_sub(2).max(3);
        let pool = Arc::new(Pool { queue: Mutex::new(Queue { jobs: VecDeque::from([Job::World(source)]), stop: false }), wake: Condvar::new() });
        let (tx, done) = channel();
        let workers = (0..max_builds + NEAR_BUILDS)
            .map(|k| {
                let (pool, tx) = (pool.clone(), tx.clone());
                std::thread::Builder::new().name(format!("world-{k}")).spawn(move || work(pool, tx)).expect("a world thread")
            })
            .collect();
        Self {
            pool,
            workers,
            done,
            max_builds,
            world: None,
            arrived: VecDeque::new(),
            sent: HashSet::new(),
            building: HashSet::new(),
            wanted: BTreeSet::new(),
            last: None,
            velocity: (0.0, 0.0),
            draw_distance: 1.0,
            facing: None,
            error: None,
            ways: None,
            tunnels_sent: false,
        }
    }

    pub fn world(&self) -> Option<&Arc<World>> {
        self.world.as_ref()
    }

    /// The share of the tiles wanted round the camera that the scene has; 0 until the world and a camera are in.
    pub fn progress(&self) -> f32 {
        if self.wanted.is_empty() {
            return 0.0;
        }
        self.wanted.iter().filter(|k| self.sent.contains(k)).count() as f32 / self.wanted.len() as f32
    }

    /// The gate a camera at map `(x, y)` looks into, as the renderer's window: ready once the nearer tiles round its
    /// far gate are in (the ride asks for them over the last 600 m).
    pub fn portal(&mut self, x: f64, y: f64) -> Option<render::Portal> {
        let world = self.world.clone()?;
        let ways = self.ways.get_or_insert_with(|| meshes::place::portals::ways(&world));
        let way = meshes::place::portals::facing(ways, x, y, crate::gates::REACH_M)?;
        let ready = TileKey::wanted(&world, way.out.x, way.out.y).iter().filter(|k| k.level <= 1).all(|k| self.sent.contains(k));
        Some(crate::gates::portal(&way, ready))
    }

    /// The world's tunnels, once, when it's in.
    pub fn take_tunnels(&mut self) -> Option<Vec<render::TunnelBore>> {
        let world = self.world.clone().filter(|_| !self.tunnels_sent)?;
        self.tunnels_sent = true;
        Some(crate::tunnels::bores(&world))
    }

    pub fn wanted_count(&self) -> usize {
        self.wanted.len()
    }

    /// Hands `apply` what has been built, for up to `budget` (at least one message), and asks for the tiles wanted
    /// round `at` (map x east, y north) that aren't in yet. Removals go at once.
    pub fn update(&mut self, at: Option<(f64, f64)>, budget: Duration, apply: &mut dyn FnMut(zwl::Message)) {
        self.update_toward(at, None, budget, apply);
    }

    /// `update`, also asking for the tiles round `beyond`, the far side of a gate the rider nears, so they're in when
    /// the camera cuts there.
    pub fn update_toward(&mut self, at: Option<(f64, f64)>, beyond: Option<(f64, f64)>, budget: Duration, apply: &mut dyn FnMut(zwl::Message)) {
        self.collect();
        let started = Instant::now();
        while let Some(message) = self.arrived.front() {
            if started.elapsed() > budget && !matches!(message, zwl::Message::LandCover(_)) {
                break;
            }
            let message = self.arrived.pop_front().expect("a message");
            if let zwl::Message::Tile(t) = &message {
                let key = TileKey::new(t.key.level as usize, t.key.x as i64, t.key.y as i64);
                self.building.remove(&key);
                // Passed while it built, the scene would only build it to drop it.
                if !self.wanted.contains(&key) {
                    continue;
                }
                self.sent.insert(key);
            }
            apply(message);
        }
        if let (Some(world), Some(at)) = (self.world.clone(), at) {
            self.stream(&world, at, beyond, apply);
        }
    }

    fn collect(&mut self) {
        while let Ok(done) = self.done.try_recv() {
            match done {
                Done::World(Ok((world, intro))) => {
                    self.world = Some(world);
                    self.tunnels_sent = false;
                    self.arrived.extend(intro);
                }
                Done::World(Err(e)) => self.error = Some(e),
                Done::Tile(_, Ok(message)) => self.arrived.push_back(message),
                Done::Tile(key, Err(e)) => {
                    self.building.remove(&key);
                    self.error = Some(e);
                }
            }
        }
    }

    fn stream(&mut self, world: &Arc<World>, (x, y): (f64, f64), beyond: Option<(f64, f64)>, apply: &mut dyn FnMut(zwl::Message)) {
        self.track(x, y, Instant::now());
        let (rx, ry) = lead(self.velocity, self.facing, self.draw_distance);
        self.wanted = TileKey::wanted_ahead(world, x, y, (x + rx, y + ry));
        if let Some((bx, by)) = beyond {
            self.wanted.extend(TileKey::wanted(world, bx, by));
        }
        // Nearest first along the way: a tile ahead counts from where the camera will be.
        let soon = (x + rx * 0.5, y + ry * 0.5);
        let distance = |k: &TileKey| {
            let c = k.center();
            (c.0 - soon.0).hypot(c.1 - soon.1)
        };
        let mut missing: Vec<TileKey> =
            self.wanted.iter().filter(|k| !self.sent.contains(k) && !self.building.contains(k)).copied().collect();
        missing.sort_by(|a, b| (a.level, distance(a)).partial_cmp(&(b.level, distance(b))).unwrap_or(std::cmp::Ordering::Equal));
        let mut near = self.building.iter().filter(|k| k.level == 0).count();
        let mut queued = vec![];
        for key in missing {
            let free = self.building.len() < self.max_builds || (key.level == 0 && near < NEAR_BUILDS);
            if !free {
                break;
            }
            self.building.insert(key);
            near += usize::from(key.level == 0);
            queued.push(Job::Tile(world.clone(), key));
        }
        if !queued.is_empty() {
            self.pool.queue.lock().unwrap_or_else(|e| e.into_inner()).jobs.extend(queued);
            self.pool.wake.notify_all();
        }
        // Old tiles stay until whatever replaces their ground is in, so the ground never opens up.
        let gone: Vec<TileKey> = self.sent.iter().filter(|k| k.can_drop(&self.wanted, &self.sent)).copied().collect();
        for key in gone {
            self.sent.remove(&key);
            let k = zwl::TileKey { level: key.level as u8, x: key.x as i32, y: key.y as i32 };
            apply(zwl::Message::TileRemove(k));
        }
    }

    /// Where the camera looks, `forward` in map axes (x east, y north), to lead the build that way while it stands.
    pub fn face(&mut self, forward: (f64, f64)) {
        let length = forward.0.hypot(forward.1);
        self.facing = (length > 1e-3).then(|| (forward.0 / length, forward.1 / length));
    }

    /// The camera's speed over the ground, smoothed over half a second; a jump (a new lap, a restart) isn't speed.
    fn track(&mut self, x: f64, y: f64, now: Instant) {
        if let Some(((lx, ly), then)) = self.last {
            let dt = now.duration_since(then).as_secs_f64();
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

impl Drop for WorldStream {
    fn drop(&mut self) {
        self.pool.queue.lock().unwrap_or_else(|e| e.into_inner()).stop = true;
        self.pool.wake.notify_all();
        // Detached: a tile mid-build finishes on its own and its result is dropped with the channel.
        self.workers.clear();
    }
}
