//! The world's meshes and scenery, built from its design as the app's `Ride/World/` builds them, encoded as the
//! WorldLink messages the app streams to its renderer: the models once, then each tile's ground, road, water and
//! placements. Floats follow the Swift expression by expression (see `simd`), so the bytes can match.

pub mod baked;
pub mod bank_skin;
pub mod climate_picture;
pub mod clutter;
pub mod drawn_ground;
pub mod glaciers;
pub mod ground;
pub mod land_cover;
pub mod link;
pub mod mesh;
pub mod minimap;
pub mod num;
pub mod pieces;
pub mod place;
pub mod random;
pub mod road_mesh;
pub mod road_profile;
pub mod scenery;
pub mod simd;
pub mod tiles;
pub mod river_water;
pub mod tunnels;
pub mod water;

use std::any::Any;
use std::collections::HashMap;
use std::sync::{Arc, Mutex};
use world::climb_data::ClimbData;
use world::landmarks::Landmark;
use world::{AeoliaDesign, AeoliaLand, WorldMap};

pub use tiles::TileKey;

/// A world to build from: its map, and what Swift keeps in static memos (landmarks, life, settlements), worked out
/// once per world here.
pub struct World {
    pub map: WorldMap,
    /// The baked level its tiles' ground and placements come from where it covers them; None builds all from the map.
    pub level: Option<Arc<baked::Baked>>,
    memo: Mutex<HashMap<&'static str, Arc<dyn Any + Send + Sync>>>,
}

impl World {
    pub fn new(map: WorldMap) -> Self {
        Self { map, level: None, memo: Mutex::new(HashMap::new()) }
    }

    /// Aeolia from its design's text and the bundled climbs' files.
    pub fn from_design(design: &str, climbs: &[Vec<u8>]) -> Result<Self, String> {
        Self::with_islands(design, climbs, &[])
    }

    /// Aeolia with the imported islands (IslandBuilder files) moored off it in order, as the app's `WorldMap.moor`.
    pub fn with_islands(design: &str, climbs: &[Vec<u8>], imported: &[Vec<u8>]) -> Result<Self, String> {
        let design = AeoliaDesign::parse(design).map_err(|e| format!("{e:?}"))?;
        let read = |files: &[Vec<u8>], what: &str| {
            files.iter().map(|b| ClimbData::read(b).ok_or(format!("unreadable {what}"))).collect::<Result<Vec<_>, _>>()
        };
        let (climbs, imported) = (read(climbs, "climb")?, read(imported, "imported island")?);
        Ok(Self::new(WorldMap::new(Arc::new(AeoliaLand::new(design)), climbs, imported)))
    }

    /// Aeolia from a baked level alone (spec/composites/island-level.md): roads, junctions, towns, landmarks, water and
    /// every tile from the level's files, the classic climbs' islands from their files (`climbs`) where the level's
    /// places put them, and the imported islands moored off it. Nothing is generated from a design.
    pub fn from_level(level: baked::Baked, climbs: &[Vec<u8>], imported: &[Vec<u8>]) -> Result<Self, String> {
        use world::climb_island::{self, ClimbIsland};
        let file = level.roads_file().ok_or("the level has no roads.json")?;
        let places = level.places().ok_or("the level has no places.json")?;
        let mut roads = baked::roads_from(&file)?;
        let mut junctions: Vec<world::road::Junction> = file
            .junctions
            .iter()
            .map(|j| world::road::Junction { id: j.id.clone(), name: j.name.clone(), x: j.x, y: j.y, elevation_m: j.elevation_m })
            .collect();
        let mut decks: HashMap<usize, world::design::BridgeKind> =
            file.roads.iter().filter_map(|r| Some((r.id, world::design::BridgeKind::named(r.deck.as_deref()?)?))).collect();
        let read = |files: &[Vec<u8>], what: &str| {
            files.iter().map(|b| ClimbData::read(b).ok_or(format!("unreadable {what}"))).collect::<Result<Vec<_>, _>>()
        };
        let mut pool = read(climbs, "climb")?;
        let mut islands: Vec<ClimbIsland> = baked::features::climb_placements(places)?
            .iter()
            .filter_map(|p| {
                let k = pool.iter().position(|c| c.id == p.id)?;
                Some(ClimbIsland::new(p, pool.remove(k)))
            })
            .collect();
        // The level's own island entry is the design's extent it was baked from.
        let extent = level
            .manifest
            .islands
            .iter()
            .find(|i| i.id == level.manifest.name)
            .map(|i| world::land::Extent::from_bounds(i.bounds))
            .unwrap_or(world::land::DEFAULT_EXTENT);
        let moored = climb_island::moored(read(imported, "imported island")?, &islands, extent);
        for island in &moored {
            junctions.extend(island.junctions());
        }
        let (links, more) = climb_island::roads(&moored, &junctions, roads.len());
        roads.extend(links);
        decks.extend(more);
        islands.extend(moored);
        let towns = baked::features::towns(places)?;
        let portals = file.portals.iter().map(|p| world::hub::Portal { id: 0, name: p.name.clone(), from: p.from.clone(), to: p.to.clone() }).collect();
        let map = WorldMap::from_parts(extent, junctions, roads, islands, decks, portals, towns);
        Ok(Self::new(map).with_level(level))
    }

    /// This world drawing its ground and placements from a baked level wherever the level has them.
    pub fn with_level(mut self, level: baked::Baked) -> Self {
        self.level = Some(Arc::new(level));
        self
    }

    /// `key`'s value, built by `build` the first time it's asked for.
    pub fn memo<T: Any + Send + Sync>(&self, key: &'static str, build: impl FnOnce(&World) -> T) -> Arc<T> {
        if let Some(v) = self.memo.lock().unwrap().get(key) {
            return v.clone().downcast().expect("memo type");
        }
        let built: Arc<dyn Any + Send + Sync> = Arc::new(build(self));
        self.memo.lock().unwrap().entry(key).or_insert(built).clone().downcast().expect("memo type")
    }

    /// The route library: the level's `routes.json` when it has one, else the world's own.
    pub fn route_entries(&self) -> Vec<world::route_library::Entry> {
        self.level.as_ref().and_then(|l| l.routes()).unwrap_or_else(|| world::route_library::entries(&self.map))
    }

    /// A library route by id (`<id>:reverse` the other way round), built from `route_entries`, its riders' room
    /// measured against the tarmac as drawn.
    pub fn route(&self, id: &str) -> Option<world::route::Route> {
        let (forward, back) = id.strip_suffix(world::route_library::REVERSE).map_or((id, false), |f| (f, true));
        // `stops:a,b,…` rides those junctions in turn, to look at a road no library route takes (a design copy's).
        let adhoc = forward.strip_prefix("stops:").map(|s| world::route_library::Entry {
            id: forward.into(),
            name: forward.into(),
            style: world::route::RouteStyle::Hills,
            stops: s.split(',').map(String::from).collect(),
        });
        let entry = adhoc.or_else(|| self.route_entries().into_iter().find(|e| e.id == forward))?;
        let mut route = world::route_library::from_entry(&self.map, &entry)?;
        if back {
            route = world::route_library::reversed(&self.map, &route);
        }
        route.measure_room(&self.paved(&route));
        Some(route)
    }

    /// The tarmac a route rides as drawn: its roads' ribbons stopping short of the junction pieces, and the pieces'
    /// carriageways, so riders through a junction keep to its piece and nobody cuts its corners.
    pub fn paved(&self, route: &world::route::Route) -> world::road_curve::PavedRoads {
        let trims = pieces::trims(self);
        let mut ridden: Vec<usize> = route.traversals.iter().map(|t| t.road).filter(|&r| r < self.map.roads.len()).collect();
        ridden.sort_unstable();
        ridden.dedup();
        let roads: Vec<_> = ridden.iter().map(|&r| (&self.map.roads[r], trims[r].0, self.map.roads[r].length_m() - trims[r].1)).collect();
        let outlines = pieces::built(self).iter().map(|b| b.outline.clone()).collect();
        world::road_curve::PavedRoads::drawn(&roads, outlines)
    }

    /// Every road's carriageway as drawn, with the junction pieces' (`paved` for the whole world): what keeps the
    /// generator's models off the road (`place::clearance`).
    pub fn tarmac(&self) -> Arc<world::road_curve::PavedRoads> {
        self.memo("tarmac", |w| {
            let trims = pieces::trims(w);
            let roads: Vec<_> = w.map.roads.iter().enumerate().map(|(r, road)| (road, trims[r].0, road.length_m() - trims[r].1)).collect();
            let outlines = pieces::built(w).iter().map(|b| b.outline.clone()).collect();
            world::road_curve::PavedRoads::drawn(&roads, outlines)
        })
    }

    /// Drops every memo, so what reads the level's files (the junctions' named pieces) is worked out again.
    pub fn forget_memos(&self) {
        self.memo.lock().unwrap().clear();
    }

    /// `Landmark.aeolia`, placed from the design or as a baked level keeps them.
    pub fn landmarks(&self) -> Arc<Vec<Landmark>> {
        self.memo("landmarks", |w| match (w.map.has_design(), w.level.as_ref().and_then(|l| l.places())) {
            (false, Some(p)) => baked::features::landmarks(p),
            _ => world::landmarks::place(&w.map),
        })
    }

    /// The water's surface where a river, canal or lake lies, metres: the design's, or the level's water.json.
    pub fn water_level(&self, x: f64, y: f64) -> Option<f64> {
        match (self.map.has_design(), self.level.as_ref().and_then(|l| l.waters())) {
            (false, Some(waters)) => waters.water_level(x, y),
            _ => self.map.land().water_level(x, y),
        }
    }

    /// The rivers, canals and lakes: the design's, or the level's water.json.
    pub fn waters(&self) -> (&[world::land::Water], &[world::land::Lake]) {
        match (self.map.has_design(), self.level.as_ref().and_then(|l| l.waters())) {
            (false, Some(waters)) => (&waters.waters, &waters.lakes),
            _ => (&self.map.land().waters, &self.map.land().lakes),
        }
    }

    /// Whether level 0 draws its fine 2 m ground here: near a road, or over a banked river's banks, whose 1:2 and 1:3
    /// faces the 4 m ground can't hold.
    pub fn fine_ground(&self, x: f64, y: f64) -> bool {
        self.map.nearest_road(x, y).is_some_and(|r| r.roadside_m() < crate::tiles::FINE_REACH_M) || self.on_banks(x, y)
    }

    /// Under a raised or flowing river's water, inside its waterline: its bed may stand above the land round it.
    pub fn under_sectioned_water(&self, x: f64, y: f64) -> bool {
        self.waters().0.iter().filter(|w| w.sectioned()).any(|w| {
            !w.line.is_far(x, y, w.widths.iter().fold(0.0, |m: f64, v| m.max(*v))) && {
                let a = w.across(x, y);
                a.d < a.section.half
            }
        })
    }

    /// On a dyke's grass, from its waterline to its land-side toe: metres past the toe (negative on the faces and crest).
    /// None off every dyke, and more than 20 m past its toe.
    pub fn dyke_face(&self, x: f64, y: f64) -> Option<f64> {
        self.waters().0.iter().filter(|w| w.extras.banks.is_some_and(|b| b.crest > 0.0)).filter_map(|w| {
            if w.line.is_far(x, y, w.reach() + 20.0) {
                return None;
            }
            let a = w.across(x, y);
            let past = a.d - a.section.reach();
            (a.d >= a.section.half && past < 20.0 && a.section.banks.is_some_and(|b| b.sides.holds(a.side))).then_some(past)
        }).reduce(f64::min)
    }

    /// Within a banked river's banks, out to where its land-side slope meets the land.
    pub fn on_banks(&self, x: f64, y: f64) -> bool {
        self.waters().0.iter().filter(|w| w.extras.banks.is_some()).any(|w| {
            !w.line.is_far(x, y, w.reach()) && {
                let a = w.across(x, y);
                a.d < a.section.reach().min(a.section.crest_band().map_or(0.0, |c| c.1) + 20.0)
            }
        })
    }

    /// On a landmark's ground, kept clear of houses.
    pub fn near_landmark(&self, x: f64, y: f64) -> bool {
        self.landmarks().iter().any(|m| {
            let f = m.kind.footprint_m();
            f > 0.0 && (m.x - x).abs() < f + 9.0 && (m.y - y).abs() < f + 9.0
        })
    }

    /// In the glade round a landmark, kept clear of trees; the lighthouse's headland is open out to its cliff.
    pub fn in_glade(&self, x: f64, y: f64) -> bool {
        self.landmarks().iter().any(|m| {
            let f = m.kind.footprint_m();
            let reach = if m.kind == world::landmarks::LandmarkKind::Lighthouse { 75.0 } else { f * 2.0 + 25.0 };
            f > 0.0 && (m.x - x).hypot(m.y - y) < reach
        })
    }
}
