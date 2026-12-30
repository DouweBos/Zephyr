//! Tiles from a baked level (spec/composites/island-level.md): the ground's heights and cover from its terrain and
//! cover files, the placements from its instance files. Where the level has nothing (a climb island, still generated,
//! or past its bounds) the tile builder generates as before, and both give the same bytes.

pub mod bake;
pub mod encode;

use crate::scenery::{SceneryInstance, TileScenery};
use crate::tiles::TileKey;
use level::dir::{cover_path, instances_path, terrain_path};
use level::{CoverTile, InstanceTile, LevelStore, Manifest, TerrainTile, TileClass, N, TILE_M};
use std::collections::{HashMap, VecDeque};
use std::sync::{Arc, Mutex};

/// Decoded tiles kept at once; a ride's rings span about 150 level tiles.
const KEEP_GROUND: usize = 192;
const KEEP_INSTANCES: usize = 256;

/// A tile's ground as the level holds it.
pub struct Ground {
    pub terrain: TerrainTile,
    pub cover: CoverTile,
}

/// One file's instances, indexed by the engine tile that placed them.
struct Placed {
    instances: Vec<level::Instance>,
    /// By (level, x, y): each instance's place in that tile's list and its index.
    baked: HashMap<(u8, i64, i64), Vec<(i64, usize)>>,
    hand: Vec<usize>,
}

struct Cache<T> {
    map: HashMap<(i64, i64), Arc<T>>,
    order: VecDeque<(i64, i64)>,
    keep: usize,
}

impl<T> Cache<T> {
    fn new(keep: usize) -> Self {
        Self { map: HashMap::new(), order: VecDeque::new(), keep }
    }
    fn forget(&mut self, k: (i64, i64)) {
        self.map.remove(&k);
        self.order.retain(|o| *o != k);
    }
    fn get_or(&mut self, k: (i64, i64), load: impl FnOnce() -> T) -> Arc<T> {
        if let Some(v) = self.map.get(&k) {
            return v.clone();
        }
        let v = Arc::new(load());
        self.map.insert(k, v.clone());
        self.order.push_back(k);
        while self.order.len() > self.keep {
            let old = self.order.pop_front().unwrap();
            self.map.remove(&old);
        }
        v
    }
}

/// A loaded level, reading its tiles' files as they're asked for.
pub struct Baked {
    pub manifest: Manifest,
    store: Box<dyn LevelStore>,
    ground: Mutex<Cache<Option<Ground>>>,
    placed: Mutex<Cache<Placed>>,
}

/// What the level says of one ground point: its height before far tiles sink beside roads, the far ground's
/// woodland in ninths, and the polder share as the shader reads it.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct GroundPoint {
    pub height: f64,
    pub forest_ninths: u8,
    pub polder: f32,
}

/// A level tile's class and, for the level's own, its ground once read (None when its files are missing).
type HeldTile = (TileClass, Option<Arc<Option<Ground>>>);

/// The level's ground round one engine tile, fetched once for its vertices.
pub struct TileGround {
    seabed: f64,
    tiles: HashMap<(i64, i64), HeldTile>,
}

impl TileGround {
    /// The level's ground at an island point on the 2 m lattice; None where the level doesn't hold it.
    pub fn point(&self, x: f64, y: f64) -> Option<GroundPoint> {
        let (hx, hy) = (x / 2.0, y / 2.0);
        if hx.fract() != 0.0 || hy.fract() != 0.0 {
            return None;
        }
        let (ix, iy) = (hx as i64, hy as i64);
        let (gx, gy) = (ix.div_euclid(2), iy.div_euclid(2));
        let n = N as i64;
        let (tile, i, j) = ((gx.div_euclid(n), gy.div_euclid(n)), gx.rem_euclid(n) as usize, gy.rem_euclid(n) as usize);
        let (class, ground) = self.tiles.get(&tile)?;
        match class {
            TileClass::Sea => Some(GroundPoint { height: self.seabed, forest_ninths: 0, polder: 0.0 }),
            TileClass::Generated => None,
            TileClass::Level => {
                let g = ground.as_ref()?.as_ref().as_ref()?;
                let slot = match (ix & 1, iy & 1) {
                    (0, 0) => None,
                    (1, 0) => Some(0),
                    (0, _) => Some(1),
                    _ => Some(2),
                };
                Some(match slot {
                    None => GroundPoint {
                        height: level::height_m(g.terrain.height(i, j)),
                        forest_ninths: g.cover.forest(i, j),
                        polder: level::polder_share(g.cover.polder(i, j)),
                    },
                    Some(k) => GroundPoint {
                        height: level::height_m(g.terrain.cell_fine(i, j)[k]),
                        forest_ninths: 0,
                        polder: level::polder_share(g.cover.cell_fine(i, j)[k]),
                    },
                })
            }
        }
    }
}

fn span(min: f64, size: f64) -> std::ops::RangeInclusive<i64> {
    (min / TILE_M).floor() as i64..=((min + size) / TILE_M).floor() as i64
}

impl Baked {
    pub fn new(store: Box<dyn LevelStore>) -> Result<Self, String> {
        let text = store.read("level.json").ok_or("no level.json")?;
        let manifest = Manifest::parse(&String::from_utf8_lossy(&text))?;
        Ok(Self::with_manifest(manifest, store))
    }

    pub fn with_manifest(manifest: Manifest, store: Box<dyn LevelStore>) -> Self {
        Self { manifest, store, ground: Mutex::new(Cache::new(KEEP_GROUND)), placed: Mutex::new(Cache::new(KEEP_INSTANCES)) }
    }

    /// A level in a folder.
    pub fn open(root: &std::path::Path) -> Result<Self, String> {
        Self::new(Box::new(level::LevelDir::new(root)))
    }

    fn class(&self, x: i64, y: i64) -> TileClass {
        self.manifest.class(x, y).unwrap_or(TileClass::Generated)
    }

    /// The level tiles a file lookup for `key` reads: its own, and one round it for placements that spill over.
    pub fn files_for(&self, key: TileKey) -> Vec<String> {
        let mut out = vec![];
        for y in span(key.min_y(), key.size()) {
            for x in span(key.min_x(), key.size()) {
                if self.class(x, y) == TileClass::Level {
                    out.push(terrain_path(x, y));
                    out.push(cover_path(x, y));
                }
            }
        }
        if self.covers(key) {
            for y in span(key.min_y() - TILE_M, key.size() + 2.0 * TILE_M) {
                for x in span(key.min_x() - TILE_M, key.size() + 2.0 * TILE_M) {
                    out.push(instances_path(x, y));
                }
            }
        }
        out
    }

    fn load_ground(&self, x: i64, y: i64) -> Arc<Option<Ground>> {
        self.ground.lock().unwrap().get_or((x, y), || {
            let terrain = self.store.read(&terrain_path(x, y)).and_then(|b| TerrainTile::decode(&b).ok())?;
            let cover = self.store.read(&cover_path(x, y)).and_then(|b| CoverTile::decode(&b).ok())?;
            Some(Ground { terrain, cover })
        })
    }

    /// The level's ground under an engine tile (its east and north edges included).
    pub fn ground(&self, key: TileKey) -> TileGround {
        let mut tiles = HashMap::new();
        for y in span(key.min_y(), key.size()) {
            for x in span(key.min_x(), key.size()) {
                let class = self.class(x, y);
                let ground = (class == TileClass::Level).then(|| self.load_ground(x, y));
                tiles.insert((x, y), (class, ground));
            }
        }
        TileGround { seabed: level::quantize_height(self.manifest.seabed), tiles }
    }

    /// Whether the level holds everything under an engine tile, so its placements come from the level.
    pub fn covers(&self, key: TileKey) -> bool {
        // The east and north edges belong to the next tiles; a tile's placements are its own.
        let inner = |min: f64| (min / TILE_M).floor() as i64..=((min + key.size() - 1e-6) / TILE_M).floor() as i64;
        inner(key.min_y()).all(|y| inner(key.min_x()).all(|x| self.class(x, y) != TileClass::Generated))
    }

    fn load_placed(&self, x: i64, y: i64) -> Arc<Placed> {
        self.placed.lock().unwrap().get_or((x, y), || {
            let text = self.store.read(&instances_path(x, y)).map(|b| String::from_utf8_lossy(&b).into_owned());
            let instances = text.and_then(|t| InstanceTile::parse(x, y, &t).ok()).map(|t| t.instances).unwrap_or_default();
            let mut placed = Placed { instances, baked: HashMap::new(), hand: vec![] };
            for (k, i) in placed.instances.iter().enumerate() {
                match i.tile {
                    Some([tx, ty, n]) => {
                        for &l in &i.levels {
                            placed.baked.entry((l, tx, ty)).or_default().push((n, k));
                        }
                    }
                    None => placed.hand.push(k),
                }
            }
            placed
        })
    }

    /// The placements of an engine tile the level covers: the baked ones in the order their tile made them, then
    /// the rest standing in it, by id. None where the level doesn't cover the tile.
    pub fn scenery(&self, key: TileKey) -> Option<TileScenery> {
        let placed = self.placements(key)?;
        Some(TileScenery { instances: placed.into_iter().map(|p| p.scenery).collect() })
    }

    /// `scenery` with each placement's level instance: its id and the level tile whose file holds it, for an editor
    /// to pick and edit it.
    pub fn placements(&self, key: TileKey) -> Option<Vec<Placement>> {
        if !self.covers(key) {
            return None;
        }
        let mut baked: Vec<(i64, Placement)> = vec![];
        let mut hand: Vec<Placement> = vec![];
        let files: Vec<((i64, i64), Arc<Placed>)> = span(key.min_y() - TILE_M, key.size() + 2.0 * TILE_M)
            .flat_map(|y| span(key.min_x() - TILE_M, key.size() + 2.0 * TILE_M).map(move |x| (x, y)))
            .map(|t| (t, self.load_placed(t.0, t.1)))
            .collect();
        let placement = |file: (i64, i64), i: &level::Instance| {
            encode::scenery(i, key.level).map(|scenery| Placement { id: i.id.clone(), file, scenery, source: i.source.clone(), locked: i.locked })
        };
        for (file, p) in &files {
            if let Some(list) = p.baked.get(&(key.level as u8, key.x, key.y)) {
                baked.extend(list.iter().filter_map(|&(n, k)| Some((n, placement(*file, &p.instances[k])?))));
            }
            for &k in &p.hand {
                let i = &p.instances[k];
                if i.levels.contains(&(key.level as u8)) && key.contains(i.at[0] as f64, i.at[1] as f64) {
                    hand.extend(placement(*file, i));
                }
            }
        }
        baked.sort_by_key(|(n, _)| *n);
        hand.sort_by(|a, b| a.id.cmp(&b.id));
        Some(baked.into_iter().map(|(_, p)| p).chain(hand).collect())
    }

    /// The junctions whose piece type the author named, from `roads.json`'s `pieces.junctions`.
    pub fn junction_kinds(&self) -> HashMap<String, crate::pieces::JunctionKind> {
        let Some(bytes) = self.store.read("roads.json") else { return HashMap::new() };
        let Ok(v) = serde_json::from_slice::<serde_json::Value>(&bytes) else { return HashMap::new() };
        named_kinds(&v["pieces"])
    }

    /// Drops what's cached of level tile `(x, y)`'s files, so the next tiles read them as written since.
    pub fn forget(&self, x: i64, y: i64) {
        self.ground.lock().unwrap().forget((x, y));
        self.placed.lock().unwrap().forget((x, y));
    }
}

/// `pieces.junctions`' named types by junction id; entries that don't parse are skipped.
pub fn named_kinds(pieces: &serde_json::Value) -> HashMap<String, crate::pieces::JunctionKind> {
    let list = pieces["junctions"].as_array().map(Vec::as_slice).unwrap_or_default();
    list.iter()
        .filter_map(|j| Some((j["junction"].as_str()?.to_string(), serde_json::from_value(j["kind"].clone()).ok()?)))
        .collect()
}

/// A placement drawn from the level, with the instance it comes from.
#[derive(Clone, Debug)]
pub struct Placement {
    pub id: String,
    /// The level tile whose instances file holds it.
    pub file: (i64, i64),
    pub scenery: SceneryInstance,
    pub source: String,
    pub locked: bool,
}

/// The roads as the world holds them, for roads.json.
pub fn roads_file(map: &world::WorldMap) -> level::RoadsFile {
    use level::roads::{Junction, Road, Surface};
    level::RoadsFile {
        spacing_m: world::route::SPACING,
        pieces: None,
        junctions: map
            .junctions
            .iter()
            .map(|j| Junction { id: j.id.clone(), name: j.name.clone(), x: j.x, y: j.y, elevation_m: j.elevation_m })
            .collect(),
        roads: map
            .roads
            .iter()
            .map(|r| Road {
                id: r.id,
                name: r.name.clone(),
                from: r.from.clone(),
                to: r.to.clone(),
                class: r.road_class.name().into(),
                half_width: r.half_width,
                reach_m: r.reach_m,
                deck: map.decks.get(&r.id).map(|d| world::design::BridgeKind::NAMES[*d as usize].to_string()),
                surfaces: r
                    .surfaces
                    .iter()
                    .map(|s| Surface {
                        start_m: s.start_m,
                        end_m: s.end_m,
                        surface: serde_json::to_value(s.surface).ok().and_then(|v| v.as_str().map(String::from)).unwrap_or_default(),
                        name: s.name.clone(),
                        half_width: s.half_width,
                    })
                    .collect(),
                bridges: r.bridges.iter().map(|&(a, b)| [a, b]).collect(),
                samples: r.samples.iter().map(|s| [s.x, s.y, s.elevation_m]).collect(),
            })
            .collect(),
    }
}

/// roads.json's roads as the world's, for drawing and riding.
pub fn roads_from(file: &level::RoadsFile) -> Result<Vec<world::road::Road>, String> {
    use world::road::{sample, Road, RoadClass};
    use world::surface::SurfaceStretch;
    file.roads
        .iter()
        .map(|r| {
            let mut road = Road::new(r.id, r.name.clone(), r.from.clone(), r.to.clone(), r.samples.iter().map(|s| sample(s[0], s[1], s[2])).collect());
            road.road_class = RoadClass::named(&r.class).ok_or(format!("road {}: no class {}", r.id, r.class))?;
            road.half_width = r.half_width;
            road.reach_m = r.reach_m;
            road.bridges = r.bridges.iter().map(|b| (b[0], b[1])).collect();
            road.surfaces = r
                .surfaces
                .iter()
                .map(|s| {
                    Ok(SurfaceStretch {
                        start_m: s.start_m,
                        end_m: s.end_m,
                        surface: serde_json::from_value(serde_json::Value::String(s.surface.clone()))
                            .map_err(|_| format!("road {}: no surface {}", r.id, s.surface))?,
                        name: s.name.clone(),
                        half_width: s.half_width,
                    })
                })
                .collect::<Result<_, String>>()?;
            Ok(road)
        })
        .collect()
}
