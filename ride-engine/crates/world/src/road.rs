//! Junctions, roads and their samples, as ZephyrKit's `RoadNetwork` has them.

use crate::route::SPACING;
use crate::surface::SurfaceStretch;

/// Road surface half-width of a main road, metres: two lanes and a red cycle lane each side.
pub const ROAD_HALF_WIDTH: f64 = 4.6;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum RoadClass {
    Boulevard,
    Country,
    Lane,
    Pass,
    Coast,
    Dyke,
    /// A country road with a two-way red fietspad on its right, beyond a grass verge.
    Polder,
    /// How a boulevard draws out of town (`SurfaceStretch::town`): its width, grey edge lines and a paved shoulder,
    /// no cycle lanes or kerbs. Never a design's class, so not in `ALL` or `NAMES`.
    Main,
    /// How the paving through a portal gate draws (`SurfaceStretch::gate`), the same on both sides of the way through:
    /// a main road's width, edge lines and shoulder with a solid centre line. Never a design's class.
    Gate,
    /// How a gravel doubletrack draws (`SurfaceStretch::track`): two ruts and a grass centre. Never a design's class.
    Doubletrack,
    /// How a narrow gravel track draws: one worn line. Never a design's class.
    NarrowTrack,
}

impl RoadClass {
    pub const ALL: [RoadClass; 7] = [Self::Boulevard, Self::Country, Self::Lane, Self::Pass, Self::Coast, Self::Dyke, Self::Polder];
    pub const NAMES: [&'static str; 7] = ["boulevard", "country", "lane", "pass", "coast", "dyke", "polder"];
    /// A dyke road's red strips run from here to its edge, metres from the centre line.
    pub const DYKE_STRIP_M: f64 = 1.45;
    /// A polder road's fietspad, metres right of the centre line.
    pub const POLDER_PATH_M: (f64, f64) = (5.5, 8.0);
    /// How much further out a polder road's verge begins on its fietspad's side than a country road's.
    pub const POLDER_PATH_VERGE_M: f64 = Self::POLDER_PATH_M.1 + 0.4 - (3.0 + 0.3);

    pub fn named(s: &str) -> Option<Self> {
        Self::NAMES.iter().position(|n| *n == s).map(|i| Self::ALL[i])
    }
    pub fn name(self) -> &'static str {
        match self {
            Self::Main => "main",
            Self::Gate => "gate",
            Self::Doubletrack => "doubletrack",
            Self::NarrowTrack => "narrowTrack",
            _ => Self::NAMES[self as usize],
        }
    }
    /// Half the carriageway's width, metres.
    pub fn half_width(self) -> f64 {
        match self {
            Self::Boulevard | Self::Main | Self::Gate => ROAD_HALF_WIDTH,
            Self::Country => 3.0,
            Self::Lane => 2.1,
            Self::Pass => 2.9,
            Self::Coast => 3.3,
            Self::Dyke => 2.9,
            Self::Polder => 3.0,
            Self::Doubletrack => 1.8,
            Self::NarrowTrack => 1.0,
        }
    }
    /// Its index in the road mesh's packed uv, the same in both renderers.
    pub fn index(self) -> usize {
        self as usize
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct Junction {
    pub id: String,
    pub name: String,
    pub x: f64,
    pub y: f64,
    pub elevation_m: f64,
}

#[derive(Clone, Copy, Debug, PartialEq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RoadSample {
    pub x: f64,
    pub y: f64,
    pub elevation_m: f64,
}

pub fn sample(x: f64, y: f64, elevation_m: f64) -> RoadSample {
    RoadSample { x, y, elevation_m }
}

/// A road between two junctions, sampled every `SPACING` metres from `from` to `to`.
#[derive(Clone, Debug, PartialEq)]
pub struct Road {
    pub id: usize,
    pub name: String,
    pub from: String,
    pub to: String,
    pub samples: Vec<RoadSample>,
    pub road_class: RoadClass,
    pub half_width: f64,
    /// What it's made of, end to end from `from`, in metres.
    pub surfaces: Vec<SurfaceStretch>,
    /// Where it crosses water on a bridge, metres from `from`.
    pub bridges: Vec<(f64, f64)>,
    /// Each bridge's kind, in `bridges`' order, where the design names any (`river::BRIDGE_KINDS`); empty: all stone.
    pub bridge_kinds: Vec<String>,
    /// Where a gravel track fords a brook, metres from its `from` end: the road dips through the water, no bridge.
    pub fords: Vec<(f64, f64)>,
    /// How far either side the ground is shaped to it, metres.
    pub reach_m: f64,
    /// Where it runs under the ground, metres from `from`.
    pub tunnels: Vec<crate::tunnel::Tunnel>,
}

impl Road {
    pub fn new(id: usize, name: String, from: String, to: String, samples: Vec<RoadSample>) -> Self {
        Self {
            id,
            name,
            from,
            to,
            samples,
            road_class: RoadClass::Boulevard,
            half_width: ROAD_HALF_WIDTH,
            surfaces: vec![],
            bridges: vec![],
            bridge_kinds: vec![],
            fords: vec![],
            reach_m: crate::road_builder::REACH_M,
            tunnels: vec![],
        }
    }

    pub fn length_m(&self) -> f64 {
        (self.samples.len() as f64 - 1.0) * SPACING
    }

    /// The kind of its `index`th bridge: stone unless the design names another.
    pub fn bridge_kind(&self, index: usize) -> &str {
        self.bridge_kinds.get(index).map_or("stone", String::as_str)
    }

    /// The tunnel `metres` lies in, if any.
    pub fn tunnel_at(&self, metres: f64) -> Option<&crate::tunnel::Tunnel> {
        self.tunnels.iter().find(|t| t.contains(metres))
    }

    pub fn is_tunnel(&self, metres: f64) -> bool {
        self.tunnel_at(metres).is_some()
    }

    pub fn is_bridge(&self, metres: f64) -> bool {
        self.bridges.iter().any(|&(a, b)| a <= metres && metres <= b)
    }

    /// Height at `metres` from the `from` end, between samples.
    pub fn elevation(&self, metres: f64) -> f64 {
        let d = crate::swift::smin(self.length_m(), crate::swift::smax(0.0, metres)) / SPACING;
        let i = (self.samples.len() - 2).min(d as usize);
        let f = d - i as f64;
        let s = &self.samples;
        s[i].elevation_m + (s[i + 1].elevation_m - s[i].elevation_m) * f
    }

    pub fn stretch(&self, metres: f64) -> Option<&SurfaceStretch> {
        self.surfaces
            .iter()
            .find(|s| metres >= s.start_m && metres < s.end_m)
            .or(if metres >= self.length_m() { self.surfaces.last() } else { None })
    }

    /// The paved shoulder past the carriageway at `metres`, as the road mesh draws a pass's, coast road's or main
    /// road's (render `ground::terrain::edge`); a town street's footpath isn't one.
    pub fn shoulder_at(&self, metres: f64) -> f64 {
        use crate::surface::RoadSurface as S;
        if self.stretch(metres).is_some_and(|s| s.gate) {
            return 1.1;
        }
        match (self.road_class, self.surface_at(metres)) {
            (_, s) if s.is_gravel() => 0.0,
            (_, S::Boardwalk | S::Bricks | S::Cobbles) => 0.0,
            (RoadClass::Pass | RoadClass::Coast | RoadClass::Main, _) => 1.1,
            _ => 0.0,
        }
    }

    /// The road's height `metres` from its from end.
    pub fn elevation_at(&self, metres: f64) -> f64 {
        let u = (metres / crate::route::SPACING).max(0.0);
        let i = (u as usize).min(self.samples.len().saturating_sub(2));
        let (a, b) = (&self.samples[i], &self.samples[i + 1]);
        a.elevation_m + (b.elevation_m - a.elevation_m) * (u - i as f64).clamp(0.0, 1.0)
    }

    pub fn half_width_at(&self, metres: f64) -> f64 {
        self.stretch(metres).map(|s| s.half_width).unwrap_or(self.half_width)
    }

    /// The widest half width within 20 m of `metres`, with its paved shoulder when `shoulder`: the paving as drawn
    /// there, its cross-sections averaged over that reach (`meshes::road_profile::blended`), is never wider, so what
    /// stands this far out stays off it.
    pub fn widest_near(&self, metres: f64, shoulder: bool) -> f64 {
        let edge = |m: f64| self.half_width_at(m) + if shoulder { self.shoulder_at(m) } else { 0.0 };
        [-20.0, -10.0, 0.0, 10.0, 20.0].iter().map(|d| edge(metres + d)).fold(0.0, f64::max)
    }

    pub fn surface_at(&self, metres: f64) -> crate::surface::RoadSurface {
        self.stretch(metres).map(|s| s.surface).unwrap_or(crate::surface::RoadSurface::Asphalt)
    }

    /// Whether a polder road's fietspad runs beside it at `metres`: on its own asphalt, not through a village's paving.
    pub fn has_path(&self, metres: f64) -> bool {
        use crate::surface::RoadSurface;
        self.road_class == RoadClass::Polder && matches!(self.surface_at(metres), RoadSurface::Asphalt | RoadSurface::Worn)
    }

    /// How much further out the verge begins on `side` (positive right) at `metres`, for the fietspad there.
    pub fn path_verge_m(&self, metres: f64, side: f64) -> f64 {
        if side > 0.0 && self.has_path(metres) { RoadClass::POLDER_PATH_VERGE_M } else { 0.0 }
    }

    /// Where the road turns back on itself.
    pub fn hairpins(&self) -> Vec<crate::hairpins::Hairpin> {
        crate::hairpins::find(&self.samples.iter().map(|s| (s.x, s.y)).collect::<Vec<_>>())
    }
}

/// One way along a road.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, serde::Serialize, serde::Deserialize)]
pub struct Traversal {
    pub road: usize,
    pub forward: bool,
}
