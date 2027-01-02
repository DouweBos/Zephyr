//! Tiles from a baked level (spec/composites/island-level.md): the ground's heights and cover from its terrain and
//! cover files, the placements from its instance files. Where the level has nothing (a climb island, still generated,
//! or past its bounds) the tile builder generates as before, and both give the same bytes.

pub mod bake;
pub mod encode;
pub mod features;
pub mod wants;

use crate::scenery::{SceneryInstance, TileScenery};
use crate::tiles::TileKey;
use level::dir::{cover_path, instances_path, terrain_path};
use level::{CoverTile, InstanceTile, LevelStore, Manifest, TerrainTile, TileClass, N, TILE_M};
use crate::clutter::DesignGround;
use crate::World;
use std::cell::{OnceCell, RefCell};
use std::sync::OnceLock;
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

/// A level tile's ground as read; None when its files are missing.
type LoadedGround = Arc<Option<Ground>>;

/// A level tile and its instances file, as read.
type PlacedFile = ((i64, i64), Arc<Placed>);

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
    fn put(&mut self, k: (i64, i64), v: Arc<T>) {
        if self.map.insert(k, v).is_none() {
            self.order.push_back(k);
        }
        while self.order.len() > self.keep {
            let old = self.order.pop_front().unwrap();
            self.map.remove(&old);
        }
    }
}

/// `k`'s value from `cache`, else loaded outside the lock (a streamed file may be waited for) and kept unless `load`
/// says a file it read is still on its way.
fn cached<T>(cache: &Mutex<Cache<T>>, k: (i64, i64), load: impl FnOnce() -> (T, bool)) -> Arc<T> {
    if let Some(v) = cache.lock().unwrap().map.get(&k) {
        return v.clone();
    }
    let (v, keep) = load();
    let v = Arc::new(v);
    if keep {
        cache.lock().unwrap().put(k, v.clone());
    }
    v
}

/// A loaded level, reading its tiles' files as they're asked for.
pub struct Baked {
    pub manifest: Manifest,
    store: Box<dyn LevelStore>,
    ground: Mutex<Cache<Option<Ground>>>,
    placed: Mutex<Cache<Placed>>,
    ditches: Mutex<Cache<Option<level::DitchTile>>>,
    places: OnceLock<Option<level::PlacesFile>>,
    waters: OnceLock<Option<world::land::Waters>>,
    land_cover: OnceLock<Option<Arc<crate::land_cover::Picture>>>,
}

/// What the level says of one ground point: its height before far tiles sink beside roads, the far ground's
/// woodland in ninths, and the polder share as the shader reads it.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct GroundPoint {
    pub height: f64,
    pub forest_ninths: u8,
    pub polder: f32,
    /// Built-up town ground (`Class::Town`) at the 4 m point at or south-west of it.
    pub built_up: bool,
    /// The climb island the ground is here, by its place in the world's list.
    pub island: Option<usize>,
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
            TileClass::Sea => Some(GroundPoint { height: self.seabed, forest_ninths: 0, polder: 0.0, built_up: false, island: None }),
            TileClass::Generated => None,
            TileClass::Level => {
                let g = ground.as_ref()?.as_ref().as_ref()?;
                let slot = match (ix & 1, iy & 1) {
                    (0, 0) => None,
                    (1, 0) => Some(0),
                    (0, _) => Some(1),
                    _ => Some(2),
                };
                let island = g.cover.island(i, j);
                let built_up = level::Class::from_byte(g.cover.class(i, j)) == level::Class::Town;
                Some(match slot {
                    None => GroundPoint {
                        height: level::height_m(g.terrain.height(i, j)),
                        forest_ninths: g.cover.forest(i, j),
                        polder: level::polder_share(g.cover.polder(i, j)),
                        built_up,
                        island,
                    },
                    Some(k) => GroundPoint {
                        height: level::height_m(g.terrain.cell_fine(i, j)[k]),
                        forest_ninths: g.cover.forest(i, j),
                        polder: level::polder_share(g.cover.cell_fine(i, j)[k]),
                        built_up,
                        island,
                    },
                })
            }
        }
    }

    /// A 4 m grid point's height (by its index from the island's origin); None where the level doesn't hold it.
    pub fn grid(&self, gx: i64, gy: i64) -> Option<f64> {
        let n = N as i64;
        match self.tiles.get(&(gx.div_euclid(n), gy.div_euclid(n)))? {
            (TileClass::Sea, _) => Some(self.seabed),
            (TileClass::Generated, _) => None,
            (TileClass::Level, ground) => {
                let g = ground.as_ref()?.as_ref().as_ref()?;
                Some(level::height_m(g.terrain.height(gx.rem_euclid(n) as usize, gy.rem_euclid(n) as usize)))
            }
        }
    }
}

/// How far past an engine tile its ground is read: the snow's lie looks 32 m round each point.
const GROUND_MARGIN_M: f64 = 40.0;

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
        Self {
            manifest,
            store,
            ground: Mutex::new(Cache::new(KEEP_GROUND)),
            placed: Mutex::new(Cache::new(KEEP_INSTANCES)),
            ditches: Mutex::new(Cache::new(KEEP_GROUND)),
            places: OnceLock::new(),
            waters: OnceLock::new(),
            land_cover: OnceLock::new(),
        }
    }

    /// A level in a folder.
    pub fn open(root: &std::path::Path) -> Result<Self, String> {
        Self::new(Box::new(level::LevelDir::new(root)))
    }

    /// A level file as the world reads it, through its store (and, streamed, the manifest it was built with).
    pub fn read(&self, path: &str) -> Option<Vec<u8>> {
        self.store.read(path)
    }

    /// A file and whether what was read may be remembered: not when it's missing but still on its way.
    fn read_kept(&self, path: &str) -> (Option<Vec<u8>>, bool) {
        let bytes = self.store.read(path);
        let keep = bytes.is_some() || !self.store.may_arrive(path);
        (bytes, keep)
    }

    fn class(&self, x: i64, y: i64) -> TileClass {
        self.manifest.class(x, y).unwrap_or(TileClass::Generated)
    }

    /// The level tiles a file lookup for `key` reads: its own, and one round it for placements that spill over.
    pub fn files_for(&self, key: TileKey) -> Vec<String> {
        let mut out = vec![];
        // A near tile's clutter and every tile's snow read the ground a few metres past its edges.
        let margin = GROUND_MARGIN_M;
        for y in span(key.min_y() - margin, key.size() + 2.0 * margin) {
            for x in span(key.min_x() - margin, key.size() + 2.0 * margin) {
                if self.class(x, y) == TileClass::Level {
                    out.push(terrain_path(x, y));
                    out.push(cover_path(x, y));
                }
            }
        }
        if key.level == 0 && self.manifest.files.ditches.is_some() && self.covers(key) {
            let (x, y) = level::tile_of(key.min_x(), key.min_y());
            out.push(level::dir::ditches_path(x, y));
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
        cached(&self.ground, (x, y), || {
            let (terrain, cover) = (self.read_kept(&terrain_path(x, y)), self.read_kept(&cover_path(x, y)));
            let keep = terrain.1 && cover.1;
            let terrain = terrain.0.and_then(|b| TerrainTile::decode(&b).ok());
            let cover = cover.0.and_then(|b| CoverTile::decode(&b).ok());
            (terrain.zip(cover).map(|(terrain, cover)| Ground { terrain, cover }), keep)
        })
    }

    /// The level's ground under an engine tile (its east and north edges included) and a little round it.
    pub fn ground(&self, key: TileKey) -> TileGround {
        let mut tiles = HashMap::new();
        let m = GROUND_MARGIN_M;
        for y in span(key.min_y() - m, key.size() + 2.0 * m) {
            for x in span(key.min_x() - m, key.size() + 2.0 * m) {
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

    /// The placements the near tiles draw inside `key` that `keep` picks, as level 1 stands them: a far tile's
    /// landmarks (`tiles::skyline`).
    pub fn skyline(&self, key: TileKey, keep: impl Fn(&SceneryInstance) -> bool) -> Vec<SceneryInstance> {
        let mut out = vec![];
        for y in span(key.min_y(), key.size()) {
            for x in span(key.min_x(), key.size()) {
                let placed = self.load_placed(x, y);
                for i in placed.instances.iter().filter(|i| i.levels.contains(&1) && key.contains(i.at[0] as f64, i.at[1] as f64)) {
                    out.extend(encode::scenery(i, 1).filter(&keep));
                }
            }
        }
        out
    }

    fn load_placed(&self, x: i64, y: i64) -> Arc<Placed> {
        cached(&self.placed, (x, y), || {
            let (bytes, keep) = self.read_kept(&instances_path(x, y));
            let text = bytes.map(|b| String::from_utf8_lossy(&b).into_owned());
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
            (placed, keep)
        })
    }

    /// The placements of an engine tile the level covers: the baked ones in the order their tile made them, then a
    /// near tile's clutter scattered from the cover, then the rest standing in it, by id. None where the level
    /// doesn't cover the tile.
    pub fn scenery(&self, key: TileKey, w: &World) -> Option<TileScenery> {
        let placed = self.placements(key, w)?;
        Some(TileScenery { instances: placed.into_iter().map(|p| p.scenery).collect() })
    }

    /// `scenery` with each placement's level instance: its id and the level tile whose file holds it, for an editor
    /// to pick and edit it. Scattered clutter reads `s<level>.<x>.<y>.<n>`, `scatter` its source, and its file the one
    /// it stands in.
    pub fn placements(&self, key: TileKey, w: &World) -> Option<Vec<Placement>> {
        if !self.covers(key) {
            return None;
        }
        let mut baked: Vec<(i64, Placement)> = vec![];
        let mut hand: Vec<Placement> = vec![];
        let files: Vec<PlacedFile> = span(key.min_y() - TILE_M, key.size() + 2.0 * TILE_M)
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
        let scattered = self.scattered(key, w, &files);
        Some(baked.into_iter().map(|(_, p)| p).chain(scattered).chain(hand).collect())
    }

    /// A near tile's clutter from the level's cover, less what the author's models win: a hand-placed or brushed
    /// model's footprint, and the spot of a removed, moved or locked piece of clutter (its line, same model, 25 cm).
    fn scattered(&self, key: TileKey, w: &World, files: &[PlacedFile]) -> Vec<Placement> {
        if key.level > 1 {
            return vec![];
        }
        let mut out = TileScenery::default();
        crate::tiles::clutter(key, w, &LevelGround::new(self, w, key), &mut out);
        let (mut standing, mut footprints) = (vec![], vec![]);
        for (_, p) in files {
            for i in &p.instances {
                if i.locked || i.levels.is_empty() {
                    standing.push((i.model.as_str(), i.at[0], i.at[1]));
                }
                let authored = i.tile.is_none() && i.source != "scatter" && i.levels.iter().any(|&l| l <= 1);
                if let (true, Some(kind)) = (authored, encode::kind_named(&i.model)) {
                    footprints.push((i.at[0] as f64, i.at[1] as f64, crate::clutter::footprint_m(kind) * i.scale as f64));
                }
            }
        }
        out.instances
            .into_iter()
            .enumerate()
            .filter_map(|(n, s)| {
                let o = s.transform.cols[3];
                let (x, y) = (o.x, -o.z);
                let model = encode::kind_name(s.kind);
                if standing.iter().any(|&(m, sx, sy)| m == model && (sx - x).abs() < 0.25 && (sy - y).abs() < 0.25) {
                    return None;
                }
                let reach = crate::clutter::footprint_m(s.kind);
                if footprints.iter().any(|&(fx, fy, r)| (fx - x as f64).hypot(fy - y as f64) < r + reach) {
                    return None;
                }
                let id = format!("s{}.{}.{}.{n}", key.level, key.x, key.y);
                Some(Placement { id, file: level::tile_of(x as f64, y as f64), scenery: s, source: "scatter".into(), locked: false })
            })
            .collect()
    }

    /// `roads.json` as written.
    pub fn roads_file(&self) -> Option<level::RoadsFile> {
        self.json("roads.json", level::RoadsFile::parse)
    }

    /// The junctions whose piece type the author named, from `roads.json`'s `pieces.junctions`.
    pub fn junction_kinds(&self) -> HashMap<String, crate::pieces::JunctionKind> {
        let Some(bytes) = self.store.read("roads.json") else { return HashMap::new() };
        let Ok(v) = serde_json::from_slice::<serde_json::Value>(&bytes) else { return HashMap::new() };
        named_kinds(&v["pieces"])
    }

    /// The route library from `routes.json`, in its order; None without one (or one that doesn't parse).
    pub fn routes(&self) -> Option<Vec<world::route_library::Entry>> {
        let text = self.store.read("routes.json")?;
        let file = level::RoutesFile::parse(&String::from_utf8_lossy(&text)).ok()?;
        file.routes
            .into_iter()
            .map(|r| {
                Some(world::route_library::Entry { id: r.id, name: r.name, style: world::route::RouteStyle::named(&r.style)?, stops: r.stops })
            })
            .collect()
    }

    /// Drops what's cached of level tile `(x, y)`'s files, so the next tiles read them as written since.
    pub fn forget(&self, x: i64, y: i64) {
        self.ground.lock().unwrap().forget((x, y));
        self.placed.lock().unwrap().forget((x, y));
        self.ditches.lock().unwrap().forget((x, y));
    }

    fn json<T>(&self, path: &str, parse: impl FnOnce(&str) -> Result<T, String>) -> Option<T> {
        self.store.read(path).and_then(|b| parse(&String::from_utf8_lossy(&b)).ok())
    }

    /// The towns, landmarks, climb islands' bridges and glaciers (`places.json`); None in a level baked before them.
    pub fn places(&self) -> Option<&level::PlacesFile> {
        self.places.get_or_init(|| self.manifest.files.places.as_ref().and_then(|p| self.json(p, level::PlacesFile::parse))).as_ref()
    }

    /// The rivers, canals and lakes (`water.json`).
    pub fn waters(&self) -> Option<&world::land::Waters> {
        self.waters
            .get_or_init(|| {
                let file = self.manifest.files.water.as_ref().and_then(|p| self.json(p, level::WaterFile::parse))?;
                Some(world::land::Waters::new(&features::rivers(&file), &features::lakes(&file)))
            })
            .as_ref()
    }

    /// The climates' picture (`climate.bin`), when the level has one.
    fn climate(&self) -> Option<Arc<crate::climate_picture::ClimatePicture>> {
        let bytes = self.store.read(self.manifest.files.climate.as_ref()?)?;
        let file = level::ClimateFile::decode(&bytes).ok()?;
        crate::climate_picture::ClimatePicture::from_file(&file).ok().map(Arc::new)
    }

    /// The land cover picture (`land_cover.bin`).
    pub fn land_cover(&self) -> Option<Arc<crate::land_cover::Picture>> {
        self.land_cover
            .get_or_init(|| {
                let bytes = self.store.read(self.manifest.files.land_cover.as_ref()?)?;
                let l = level::LandCover::decode(&bytes).ok()?;
                Some(Arc::new(crate::land_cover::Picture {
                    min_x: l.min_x,
                    min_y: l.min_y,
                    step: l.step,
                    width: l.width,
                    height: l.height,
                    texels: l.texels,
                    shore: l.shore,
                    climate: self.climate(),
                }))
            })
            .clone()
    }

    /// A near tile's ditch water as baked; None where the level doesn't cover the tile or keeps no ditches.
    pub fn ditches(&self, key: TileKey) -> Option<level::NearDitches> {
        if key.level != 0 || self.manifest.files.ditches.is_none() || !self.covers(key) {
            return None;
        }
        let (x, y) = level::tile_of(key.min_x(), key.min_y());
        let tile = cached(&self.ditches, (x, y), || {
            let (bytes, keep) = self.read_kept(&level::dir::ditches_path(x, y));
            (bytes.filter(|b| !b.is_empty()).and_then(|b| level::DitchTile::decode(&b).ok()), keep)
        });
        let per = level::ditches::NEAR as i64;
        let (i, j) = (key.x - x * per, key.y - y * per);
        Some(tile.as_ref().as_ref().map(|t| t.near[(j * per + i) as usize].clone()).unwrap_or_default())
    }
}

/// `pieces.junctions`' named types by junction id; entries that don't parse are skipped.
pub fn named_kinds(pieces: &serde_json::Value) -> HashMap<String, crate::pieces::JunctionKind> {
    let list = pieces["junctions"].as_array().map(Vec::as_slice).unwrap_or_default();
    list.iter()
        .filter_map(|j| Some((j["junction"].as_str()?.to_string(), serde_json::from_value(j["kind"].clone()).ok()?)))
        .collect()
}

/// The level's 4 m grid for scattering clutter round one engine tile: its own tiles' heights and classes, the open
/// sea's floor, and the generator's where the level doesn't hold the ground (a climb island's tiles).
pub struct LevelGround<'a> {
    baked: &'a Baked,
    w: &'a World,
    key: TileKey,
    seabed: i32,
    tiles: RefCell<HashMap<(i64, i64), LoadedGround>>,
    design: OnceCell<DesignGround<'a>>,
}

impl<'a> LevelGround<'a> {
    pub fn new(baked: &'a Baked, w: &'a World, key: TileKey) -> Self {
        let seabed = level::height_units(level::quantize_height(baked.manifest.seabed));
        Self { baked, w, key, seabed, tiles: RefCell::new(HashMap::new()), design: OnceCell::new() }
    }

    fn design(&self) -> &DesignGround<'a> {
        self.design.get_or_init(|| DesignGround::new(self.w, self.key.min_x(), self.key.min_y(), self.key.size()))
    }
}

impl crate::clutter::Ground for LevelGround<'_> {
    fn point(&self, gx: i64, gy: i64) -> (i32, u8) {
        let n = N as i64;
        let t = (gx.div_euclid(n), gy.div_euclid(n));
        match self.baked.class(t.0, t.1) {
            TileClass::Sea => (self.seabed, level::Class::Sea as u8),
            TileClass::Generated => self.design().point(gx, gy),
            TileClass::Level => {
                let g = self.tiles.borrow_mut().entry(t).or_insert_with(|| self.baked.load_ground(t.0, t.1)).clone();
                match g.as_ref() {
                    Some(g) => {
                        let (i, j) = (gx.rem_euclid(n) as usize, gy.rem_euclid(n) as usize);
                        (g.terrain.height(i, j), g.cover.class(i, j))
                    }
                    None => self.design().point(gx, gy),
                }
            }
        }
    }

    fn island(&self, gx: i64, gy: i64) -> Option<usize> {
        let n = N as i64;
        let t = (gx.div_euclid(n), gy.div_euclid(n));
        match self.baked.class(t.0, t.1) {
            TileClass::Sea => None,
            TileClass::Generated => self.design().island(gx, gy),
            TileClass::Level => {
                let g = self.tiles.borrow_mut().entry(t).or_insert_with(|| self.baked.load_ground(t.0, t.1)).clone();
                match g.as_ref() {
                    Some(g) => g.cover.island(gx.rem_euclid(n) as usize, gy.rem_euclid(n) as usize),
                    None => self.design().island(gx, gy),
                }
            }
        }
    }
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
        portals: map.portals.iter().map(|p| level::roads::Portal { name: p.name.clone(), from: p.from.clone(), to: p.to.clone() }).collect(),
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
                        town: s.town,
                        gate: s.gate,
                        sunken: s.sunken,
                        track: s.track,
                    })
                    .collect(),
                bridges: r.bridges.iter().map(|&(a, b)| [a, b]).collect(),
                bridge_kinds: r.bridge_kinds.clone(),
                fords: r.fords.iter().map(|&(a, b)| [a, b]).collect(),
                tunnels: r
                    .tunnels
                    .iter()
                    .map(|t| level::roads::Tunnel { start_m: t.start_m, end_m: t.end_m, style: t.style.name().into(), name: t.name.clone() })
                    .collect(),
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
            road.bridge_kinds = r.bridge_kinds.clone();
            road.fords = r.fords.iter().map(|f| (f[0], f[1])).collect();
            road.tunnels = r
                .tunnels
                .iter()
                .map(|t| {
                    let style = world::tunnel::TunnelStyle::named(&t.style).ok_or(format!("road {}: no tunnel style {}", r.id, t.style))?;
                    Ok(world::tunnel::Tunnel { start_m: t.start_m, end_m: t.end_m, style, name: t.name.clone() })
                })
                .collect::<Result<_, String>>()?;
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
                        town: s.town,
                        gate: s.gate,
                        sunken: s.sunken,
                        track: s.track,
                    })
                })
                .collect::<Result<_, String>>()?;
            Ok(road)
        })
        .collect()
}
