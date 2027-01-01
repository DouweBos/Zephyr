//! `level.json`: the level's manifest.

use serde::{Deserialize, Serialize};

/// What a level tile holds.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TileClass {
    /// Open sea at the seabed's depth: no terrain or cover file, perhaps instances (boats, birds).
    Sea,
    /// Terrain and cover files from the level.
    Level,
    /// Built by the generator for now (a climb island's ground).
    Generated,
}

impl TileClass {
    fn mark(self) -> char {
        match self {
            Self::Sea => '.',
            Self::Level => '#',
            Self::Generated => 'g',
        }
    }
    fn of(c: char) -> Option<Self> {
        match c {
            '.' => Some(Self::Sea),
            '#' => Some(Self::Level),
            'g' => Some(Self::Generated),
            _ => None,
        }
    }
}

/// An island of the level: Aeolia from its files, the climb islands still generated from their climb data.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct IslandEntry {
    pub id: String,
    /// `level` or `generated`.
    pub source: String,
    /// Its extent in island metres: min x, min y, max x, max y.
    pub bounds: [f64; 4],
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Light {
    /// Towards the sun, in world space (x east, y up, z south).
    pub sun_direction: [f32; 3],
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Files {
    pub roads: String,
    pub routes: String,
    pub terrain: String,
    pub cover: String,
    pub instances: String,
    /// The towns, landmarks and climb islands' bridges (`places.json`); absent in a level baked before them.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub places: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub water: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub land_cover: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub ditches: Option<String>,
    /// The climates' picture (`climate.bin`), only when the island has a climate other than temperate.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub climate: Option<String>,
}

impl Default for Files {
    fn default() -> Self {
        Self {
            roads: "roads.json".into(),
            routes: "routes.json".into(),
            terrain: "terrain/".into(),
            cover: "cover/".into(),
            instances: "instances/".into(),
            places: Some(crate::dir::PLACES.into()),
            water: Some(crate::dir::WATER.into()),
            land_cover: Some(crate::dir::LAND_COVER.into()),
            ditches: Some("ditches/".into()),
            climate: None,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Manifest {
    pub format: u32,
    pub name: String,
    pub tile_m: f64,
    pub grid_m: f64,
    pub height_units_per_m: f64,
    pub sea_level: f64,
    /// The open sea's ground, metres.
    pub seabed: f64,
    /// The tiles the level covers: min x, min y, max x, max y, inclusive.
    pub bounds: [i64; 4],
    pub islands: Vec<IslandEntry>,
    pub light: Light,
    pub files: Files,
    /// One row per tile row from the north (`bounds[3]`) down, a character per tile from the west: `.` open sea,
    /// `#` the level's terrain, `g` generated.
    pub tiles: Vec<String>,
    /// The far (4 km) tiles with land in them, x and y: every tile the world draws from afar.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub far: Vec<[i64; 2]>,
}

impl Manifest {
    pub fn new(name: &str, bounds: [i64; 4], seabed: f64, sun_direction: [f32; 3]) -> Self {
        let width = (bounds[2] - bounds[0] + 1) as usize;
        let rows = (bounds[3] - bounds[1] + 1) as usize;
        Self {
            format: crate::FORMAT,
            name: name.into(),
            tile_m: crate::TILE_M,
            grid_m: crate::GRID_M,
            height_units_per_m: crate::HEIGHT_UNITS_PER_M,
            sea_level: 0.0,
            seabed,
            bounds,
            islands: vec![],
            light: Light { sun_direction },
            files: Files::default(),
            tiles: vec![".".repeat(width); rows],
            far: vec![],
        }
    }

    pub fn parse(text: &str) -> Result<Self, String> {
        let m: Self = serde_json::from_str(text).map_err(|e| format!("level.json: {e}"))?;
        if m.format != crate::FORMAT {
            return Err(format!("level.json is format {} (this reads {})", m.format, crate::FORMAT));
        }
        if m.tile_m != crate::TILE_M || m.grid_m != crate::GRID_M || m.height_units_per_m != crate::HEIGHT_UNITS_PER_M {
            return Err("level.json's tile, grid or height units differ from this reader's".into());
        }
        let width = (m.bounds[2] - m.bounds[0] + 1) as usize;
        if m.tiles.len() != (m.bounds[3] - m.bounds[1] + 1) as usize
            || m.tiles.iter().any(|r| r.chars().count() != width || r.chars().any(|c| TileClass::of(c).is_none()))
        {
            return Err("level.json's tiles don't match its bounds".into());
        }
        Ok(m)
    }

    pub fn to_text(&self) -> String {
        crate::json::pretty(&serde_json::to_value(self).expect("manifest serialises"))
    }

    pub fn contains(&self, x: i64, y: i64) -> bool {
        x >= self.bounds[0] && x <= self.bounds[2] && y >= self.bounds[1] && y <= self.bounds[3]
    }

    /// A tile's class; None outside the bounds.
    pub fn class(&self, x: i64, y: i64) -> Option<TileClass> {
        if !self.contains(x, y) {
            return None;
        }
        let row = &self.tiles[(self.bounds[3] - y) as usize];
        row.chars().nth((x - self.bounds[0]) as usize).and_then(TileClass::of)
    }

    pub fn set_class(&mut self, x: i64, y: i64, class: TileClass) {
        assert!(self.contains(x, y), "tile {x},{y} outside the level");
        let row = &mut self.tiles[(self.bounds[3] - y) as usize];
        let mut chars: Vec<char> = row.chars().collect();
        chars[(x - self.bounds[0]) as usize] = class.mark();
        *row = chars.into_iter().collect();
    }

    /// Whether the level holds everything the engine builds, so it needs no design: its places, water, land cover and
    /// ditches, the far tiles, and every tile's ground (none left to the generator).
    pub fn stands_alone(&self) -> bool {
        let f = &self.files;
        f.places.is_some() && f.water.is_some() && f.land_cover.is_some() && f.ditches.is_some() && !self.far.is_empty()
            && self.tiles.iter().all(|r| !r.contains(TileClass::Generated.mark()))
    }

    /// Every tile of a class, west to east and south to north.
    pub fn tiles_of(&self, class: TileClass) -> Vec<(i64, i64)> {
        let mut out = vec![];
        for y in self.bounds[1]..=self.bounds[3] {
            for x in self.bounds[0]..=self.bounds[2] {
                if self.class(x, y) == Some(class) {
                    out.push((x, y));
                }
            }
        }
        out
    }
}
