//! Aeolia as authored in `aeolia.json` (spec/composites/aeolia-world-design.md). Positions in kilometres (x east,
//! y north); heights, widths and radii in metres. Decoded with the same required and optional keys as ZephyrKit.

use crate::road::RoadClass;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Biome {
    Meadow,
    Polder,
    Dunes,
    Marsh,
    Fields,
    Heath,
    Vineyard,
    Forest,
    Alpine,
}

impl Biome {
    pub const ALL: [Biome; 9] = [
        Biome::Meadow,
        Biome::Polder,
        Biome::Dunes,
        Biome::Marsh,
        Biome::Fields,
        Biome::Heath,
        Biome::Vineyard,
        Biome::Forest,
        Biome::Alpine,
    ];
    pub const NAMES: [&'static str; 9] = ["meadow", "polder", "dunes", "marsh", "fields", "heath", "vineyard", "forest", "alpine"];

    pub fn index(self) -> usize {
        self as usize
    }
    pub fn name(self) -> &'static str {
        Self::NAMES[self as usize]
    }
    pub fn named(s: &str) -> Option<Self> {
        Self::NAMES.iter().position(|n| *n == s).map(|i| Self::ALL[i])
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CoastKind {
    Beach,
    Cliff,
    Dyke,
    Dune,
    Flat,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BridgeKind {
    Viaduct,
    CableStayed,
    Girder,
    Causeway,
}

impl BridgeKind {
    pub const NAMES: [&'static str; 4] = ["viaduct", "cableStayed", "girder", "causeway"];
    pub fn named(s: &str) -> Option<Self> {
        match s {
            "viaduct" => Some(Self::Viaduct),
            "cableStayed" => Some(Self::CableStayed),
            "girder" => Some(Self::Girder),
            "causeway" => Some(Self::Causeway),
            _ => None,
        }
    }
    pub fn name(self) -> &'static str {
        Self::NAMES[self as usize]
    }
    /// A deck in the air rather than an embankment.
    pub fn is_deck(self) -> bool {
        self != Self::Causeway
    }
}

#[derive(Clone, Debug)]
pub struct CoastPoint {
    pub x: f64,
    pub y: f64,
    pub kind: CoastKind,
    /// A cliff's height above the sea, metres.
    pub height: f64,
}

#[derive(Clone, Debug)]
pub struct Region {
    pub name: String,
    pub biome: Biome,
    pub base: f64,
    pub relief: f64,
    pub scale: f64,
    pub forest: f64,
    pub polygon: Vec<Vec<f64>>,
    pub weight: f64,
    /// Its climate's name (`climate.rs`); none is temperate.
    pub climate: Option<String>,
    /// Its own surface over the relief (a tilt, dunes, washes); none leaves the relief as it rolls.
    pub surface: Option<RegionSurface>,
    /// A sharp edge: the region holds its own height right to its border and drops from there in a cliff and talus,
    /// rather than blending over 700 m either side; none blends.
    pub edge: Option<RegionEdge>,
}

/// `"edge"`: the cliff's and the talus's widths outside the border, metres, and optionally the stretches (`lines`, km)
/// where it's sharp; elsewhere the border blends as usual.
#[derive(Clone, Debug)]
pub struct RegionEdge {
    pub cliff: f64,
    pub talus: f64,
    pub lines: Vec<Vec<Vec<f64>>>,
}

/// `"surface"`: `tilt` [bearing the ground falls toward, m a km], `dunes` [height m, wavelength km, bearing the wind
/// blows toward], `washes` dry channels cut down into it.
#[derive(Clone, Debug, Default)]
pub struct RegionSurface {
    pub tilt: Option<[f64; 2]>,
    pub dunes: Option<[f64; 3]>,
    pub washes: Vec<Wash>,
}

/// A dry channel, km: x, y, depth in metres; `width` km across its floor and walls.
#[derive(Clone, Debug)]
pub struct Wash {
    pub width: f64,
    pub line: Vec<Vec<f64>>,
}

#[derive(Clone, Debug)]
pub struct Ridge {
    pub name: String,
    pub slope: f64,
    pub line: Vec<Vec<f64>>,
    /// `"whole"`: its flanks drawn as far as their wander carries them, so none stops in a straight step where other
    /// ground holds it up; off, as older ridges are, keeps their ground exact.
    pub whole: bool,
}

#[derive(Clone, Debug)]
pub struct Flat {
    pub name: String,
    pub x: f64,
    pub y: f64,
    pub inner: f64,
    pub outer: f64,
    pub level: f64,
}

#[derive(Clone, Debug)]
pub struct River {
    pub name: String,
    pub canal: bool,
    pub valley: Vec<f64>,
    /// x, y, water level, width in metres.
    pub line: Vec<Vec<f64>>,
    /// Water held above the land, flow and structures (`river.rs`); none of them on a plain channel.
    pub extras: crate::river::RiverExtras,
}

#[derive(Clone, Debug)]
pub struct Lake {
    pub name: String,
    pub level: f64,
    pub polygon: Vec<Vec<f64>>,
    /// The river draining it.
    pub outflow: Option<String>,
    /// A natural shore: wandering, with a reedy shelf, rather than drawn to its outline (unset on the shipped lakes).
    pub natural: bool,
}

#[derive(Clone, Debug)]
pub struct JunctionPlan {
    pub id: String,
    pub name: String,
    pub x: f64,
    pub y: f64,
    pub elevation: Option<f64>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Grade {
    Follow,
    Steady,
}

#[derive(Clone, Debug, Default)]
pub struct Follow {
    pub coast: Option<f64>,
    pub river: Option<String>,
    pub offset: Option<f64>,
}

/// A sector: shares of the road from `from`, its surface's name and its own name.
#[derive(Clone, Debug)]
pub struct Sector {
    pub from: f64,
    pub to: f64,
    pub surface: String,
    pub name: Option<String>,
}

#[derive(Clone, Debug)]
pub struct RoadPlan {
    pub name: String,
    pub from: String,
    pub to: String,
    pub path: Vec<Vec<f64>>,
    pub radius: f64,
    pub wiggle: f64,
    pub road_class: RoadClass,
    pub grade: Grade,
    pub max_grade: f64,
    pub smoothing: i64,
    pub lift: f64,
    pub reach: Option<f64>,
    pub sectors: Vec<Sector>,
    /// Shares of the road from `from` that run through a town: a boulevard draws its red cycle lanes, kerbs and
    /// footpaths only there, and is a main road with grey edge lines and a shoulder elsewhere.
    pub town: Vec<(f64, f64)>,
    /// Shares of the road from `from` sunk between steep banks whose trees meet overhead: a holle weg.
    pub sunken: Vec<(f64, f64)>,
    pub patched: bool,
    pub follow: Option<Follow>,
    /// Carried on its bridge across the sea the whole way, at an even grade between its ends (the Summit Bridge).
    pub deck: Option<BridgeKind>,
    /// The bridges it crosses rivers on, where the design names their kind or clearance.
    pub bridges: Vec<crate::river::RoadBridge>,
    /// Stretches that run under the ground (spec/composites/tunnels.md).
    pub tunnels: Vec<crate::tunnel::TunnelPlan>,
    /// A gravel track's class, which sets its grade cap when `maxGrade` is unset (`Track::max_grade`).
    pub track: Option<Track>,
    /// How its gravel rides: hardpack, fine, chunky, sand or forest (data for now; the surface draws one gravel).
    pub gravel: Option<String>,
    /// Junctions a gravel track crosses it at, at grade: the road stays whole and is pinned to each one's height.
    pub crossings: Vec<String>,
}

/// A track's class: a doubletrack with a grass centre, or a narrow one a mule could take over a pass.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Track {
    Doubletrack,
    Narrow,
}

impl Track {
    pub const NAMES: [&'static str; 2] = ["doubletrack", "narrow"];
    pub fn named(name: &str) -> Option<Track> {
        match name {
            "doubletrack" => Some(Track::Doubletrack),
            "narrow" => Some(Track::Narrow),
            _ => None,
        }
    }
    /// The grade a track may climb at when its road sets none: steeper than the 10% every road class keeps.
    pub fn max_grade(self) -> f64 {
        match self {
            Track::Doubletrack => 0.12,
            Track::Narrow => 0.15,
        }
    }
}

pub const GRAVEL_GRADES: [&str; 5] = ["hardpack", "fine", "chunky", "sand", "forest"];

#[derive(Clone, Debug)]
pub struct LandmarkPlan {
    pub kind: String,
    pub name: String,
    pub point: Option<Vec<f64>>,
    pub moored: Option<Vec<f64>>,
    pub heading: Option<f64>,
    pub road: Option<String>,
    pub fraction: Option<f64>,
    pub side: Option<f64>,
}

#[derive(Clone, Debug)]
pub struct BridgePlan {
    pub island: String,
    pub bridgehead: String,
    pub kind: BridgeKind,
    pub name: String,
    pub foot: Vec<f64>,
    pub heading: f64,
    pub foot_elevation: Option<f64>,
}

/// Summit Isle: its plaza junction and the climbs its gates lead to, in their order round it.
#[derive(Clone, Debug, PartialEq)]
pub struct HubPlan {
    pub plaza: String,
    pub climbs: Vec<String>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TownKind {
    Harbour,
    Market,
    Village,
    Hamlet,
}

impl TownKind {
    pub const NAMES: [&'static str; 4] = ["harbour", "market", "village", "hamlet"];
    pub fn named(s: &str) -> Option<Self> {
        match s {
            "harbour" => Some(Self::Harbour),
            "market" => Some(Self::Market),
            "village" => Some(Self::Village),
            "hamlet" => Some(Self::Hamlet),
            _ => None,
        }
    }
    pub fn name(self) -> &'static str {
        Self::NAMES[self as usize]
    }
}

/// How a town builds: its houses' style. Limburg builds in vakwerk (black timber, white infill) and marl.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum TownStyle {
    #[default]
    Plain,
    Limburg,
}

impl TownStyle {
    pub const NAMES: [&'static str; 2] = ["plain", "limburg"];
    pub fn named(s: &str) -> Option<Self> {
        match s {
            "plain" => Some(Self::Plain),
            "limburg" => Some(Self::Limburg),
            _ => None,
        }
    }

    pub fn name(self) -> &'static str {
        Self::NAMES[self as usize]
    }
}

/// A stretch of road lined with a terrace: shares of the way along it, on the left, the right or both (-1, 1, 0).
#[derive(Clone, Debug)]
pub struct Street {
    pub road: String,
    pub from: f64,
    pub to: f64,
    pub side: i64,
    pub kind: TownKind,
}

/// A paved village centre: junction, paving, metres along each road out of it.
#[derive(Clone, Debug)]
pub struct Centre {
    pub junction: String,
    pub paving: String,
    pub metres: f64,
}

/// Land off the main coast, its own ring of coast points; the land is the union of the coast and every islet.
#[derive(Clone, Debug)]
pub struct Islet {
    pub name: String,
    pub coast: Vec<CoastPoint>,
}

#[derive(Clone, Debug)]
pub struct AeoliaDesign {
    /// The map the island is shaped on, km: min x, min y, max x, max y; `land::DEFAULT_EXTENT` when unset.
    pub extent: Option<[f64; 4]>,
    pub coast: Vec<CoastPoint>,
    pub islets: Vec<Islet>,
    pub default: Region,
    pub regions: Vec<Region>,
    pub ridges: Vec<Ridge>,
    pub flats: Vec<Flat>,
    pub rivers: Vec<River>,
    pub lakes: Vec<Lake>,
    /// Open ground in the woods, km: x, y, radius.
    pub clearings: Vec<Vec<f64>>,
    pub junctions: Vec<JunctionPlan>,
    pub roads: Vec<RoadPlan>,
    pub centres: Vec<Centre>,
    /// Junction and town kind, as written.
    pub towns: Vec<Vec<String>>,
    pub streets: Vec<Street>,
    pub landmarks: Vec<LandmarkPlan>,
    pub bridges: Vec<BridgePlan>,
    pub hub: Option<HubPlan>,
    /// The design's own climates, over and beside the library's (`climate::Climates`).
    pub climates: Vec<crate::climate::Climate>,
    /// `"seabed": "blended"`: the seabed's falloff blends the coast's kinds along the shore rather than taking the
    /// nearest edge's, so a cliff beside a beach leaves no wedge; off by default, keeping the shipped ground exact.
    pub blended_seabed: bool,
    /// Deep water along a line out at sea (a fjord's basin), its floor set by depth rather than distance to shore.
    pub basins: Vec<Basin>,
}

/// A sea floor along a line, km: x, y, depth in metres (negative); `width` km across its flat floor and walls.
#[derive(Clone, Debug)]
pub struct Basin {
    pub name: String,
    pub width: f64,
    pub line: Vec<Vec<f64>>,
    /// Walls rising from its shores into high ground: [height at the mouth m, at the head m, reach km], the ground
    /// falling back to its own over the reach; none leaves the coast as it is.
    pub walls: Option<[f64; 3]>,
    /// Side valleys whose floors end high on the walls.
    pub hanging: Vec<Hanging>,
}

/// A hanging valley, km: its line from the fjord's shore inland, `width` across, its floor `floor` metres up at the lip.
#[derive(Clone, Debug)]
pub struct Hanging {
    pub width: f64,
    pub floor: f64,
    pub line: Vec<Vec<f64>>,
}

pub const DEFAULT_MAX_GRADE: f64 = 0.10;
pub const DEFAULT_SMOOTHING: i64 = 20;

#[path = "design_decode.rs"]
mod decode;
