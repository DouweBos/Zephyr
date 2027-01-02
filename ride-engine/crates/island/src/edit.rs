//! One change to Aeolia's design (spec/composites/island-editor.md): the CLI and MCP tools make these, so each is
//! scriptable, undoable and tested. Positions in km (x east, y north); heights, widths and radii in metres.
use crate::commands::{self, Kind};
use crate::json::Json;

pub type R<T> = Result<T, String>;

/// Which landmark or region: its index in the design, or its name where that's unique.
#[derive(Clone, Debug, PartialEq)]
pub enum Pick {
    Index(i64),
    Name(String),
}

/// Where a landmark stands: at a point, moored afloat, or beside a road a share of the way along it.
#[derive(Clone, Debug, PartialEq)]
pub enum Spot {
    Point(f64, f64),
    Moored(f64, f64),
    Road(String, f64, f64),
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct RoadSettings {
    pub name: Option<String>,
    pub from: Option<String>,
    pub to: Option<String>,
    pub road_class: Option<String>,
    pub radius: Option<f64>,
    pub wiggle: Option<f64>,
    pub grade: Option<String>,
    pub max_grade: Option<f64>,
    pub lift: Option<f64>,
    pub reach: Option<f64>,
    pub smoothing: Option<f64>,
    pub patched: Option<bool>,
    pub town: Option<Vec<(f64, f64)>>,
    pub sunken: Option<Vec<(f64, f64)>>,
    /// The road's surfaces in full, replacing what it had; empty for none.
    pub sectors: Option<Vec<SectorRow>>,
    /// A bridge kind to carry it across the sea on, or "none" to lay it on the ground again.
    pub deck: Option<String>,
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct RegionSettings {
    pub name: Option<String>,
    pub biome: Option<String>,
    pub base: Option<f64>,
    pub relief: Option<f64>,
    pub scale: Option<f64>,
    pub forest: Option<f64>,
    pub weight: Option<f64>,
    pub climate: Option<String>,
}

/// A stretch of a road's surface as `aeolia.json` writes it: shares of the road from its start, the surface, a name.
#[derive(Clone, Debug, PartialEq)]
pub struct SectorRow {
    pub from: f64,
    pub to: f64,
    pub surface: String,
    pub name: Option<String>,
}

/// A point of a coast ring as `aeolia.json` writes it: where, how the land meets the sea there, a cliff's height.
#[derive(Clone, Debug, PartialEq)]
pub struct CoastRow {
    pub x: f64,
    pub y: f64,
    pub kind: String,
    pub height: Option<f64>,
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct BridgeSettings {
    pub bridgehead: Option<String>,
    pub foot: Option<Vec<f64>>,
    pub heading: Option<f64>,
    pub kind: Option<String>,
    pub name: Option<String>,
    /// None leaves it; `Some(None)` clears it, keeping the climb's real heights.
    pub foot_elevation: Option<Option<f64>>,
}

#[derive(Clone, Debug, PartialEq)]
pub enum Edit {
    AddJunction { id: String, name: String, x: f64, y: f64, elevation: Option<f64> },
    MoveJunction { id: String, x: f64, y: f64 },
    RenameJunction { id: String, name: String },
    SetJunctionElevation { id: String, elevation: Option<f64> },
    RemoveJunction { id: String },
    AddRoad { name: String, from: String, to: String, path: Vec<Vec<f64>>, settings: RoadSettings },
    RemoveRoad { name: String },
    SetRoad { name: String, settings: RoadSettings },
    MoveRoadPoint { road: String, index: i64, x: f64, y: f64 },
    InsertRoadPoint { road: String, index: i64, x: f64, y: f64, radius: Option<f64> },
    RemoveRoadPoint { road: String, index: i64 },
    SetRoadPoint { road: String, index: i64, radius: Option<f64>, pin: Option<f64> },
    /// A stretch of a road run under the ground, in metres from its `from` end.
    AddTunnel { road: String, from: f64, to: f64, style: String, name: Option<String> },
    SetTunnel { road: String, index: i64, from: Option<f64>, to: Option<f64>, style: Option<String>, name: Option<String> },
    RemoveTunnel { road: String, index: i64 },
    PaintRegion { polygon: Vec<Vec<f64>>, settings: RegionSettings },
    SetRegion { pick: Pick, settings: RegionSettings },
    RemoveRegion { pick: Pick },
    MoveRegionPoint { pick: Pick, index: i64, x: f64, y: f64 },
    InsertRegionPoint { pick: Pick, index: i64, x: f64, y: f64 },
    RemoveRegionPoint { pick: Pick, index: i64 },
    SetTown { junction: String, kind: String, style: Option<String> },
    RemoveTown { junction: String },
    SetCentre { junction: String, paving: String, metres: f64 },
    AddLandmark { kind: String, name: String, spot: Spot, heading: Option<f64> },
    MoveLandmark { pick: Pick, spot: Spot, heading: Option<f64> },
    RemoveLandmark { pick: Pick },
    SetBridge { island: String, settings: BridgeSettings },
    RemoveBridge { island: String },
    /// Summit Isle's plaza junction and the climbs its gates lead to, in order.
    SetHub { plaza: String, climbs: Vec<String> },
    MoveCoastPoint { index: i64, x: f64, y: f64 },
    InsertCoastPoint { index: i64, x: f64, y: f64, kind: String, height: Option<f64> },
    RemoveCoastPoint { index: i64 },
    /// None leaves the kind or height as it is; a height only counts on a cliff.
    SetCoastPoint { index: i64, kind: Option<String>, height: Option<f64> },
    /// Ground eased to `level` metres inside `inner` km of a point, back to the land by `outer`: a town's or harbour's flat.
    AddFlat { name: String, x: f64, y: f64, inner: f64, outer: f64, level: f64 },
    RemoveFlat { pick: Pick },
    /// Still water at `level` metres filling a polygon `[[x, y], …]`, its shore rising gently from it.
    AddLake { name: String, level: f64, polygon: Vec<Vec<f64>> },
    RemoveLake { pick: Pick },
    /// Land off the coast with its own ring of coast points, joined to the island where it overlaps it.
    AddIslet { name: String, coast: Vec<CoastRow> },
    RemoveIslet { pick: Pick },
    /// A crest line `[[x, y, crest m], …]` the ground rises to, falling `slope` metres a km on its flanks; one point is a knoll.
    AddRidge { name: String, line: Vec<Vec<f64>>, slope: f64 },
    RemoveRidge { pick: Pick },
    /// The map the island is shaped on, km; everything on it must stay 1 km inside.
    SetExtent { min_x: f64, min_y: f64, max_x: f64, max_y: f64 },
    /// A surface laid over `from`…`to`, shares of the road from its start, optionally named (a timed sector).
    AddSector { road: String, sector: SectorRow },
    RemoveSector { road: String, index: i64 },
    /// Rivers, their structures, a road's bridges and a lake's outflow (`river_edit.rs`).
    River(crate::river_edit::RiverEdit),
    /// Locks, coast and region shaping, ridges and imports (`map_edit.rs`).
    Map(crate::map_edit::MapEdit),
    /// A climate of the design's own: `from` another's profile, or its own or the library's, with these fields set.
    SetClimate { name: String, from: Option<String>, fields: Vec<(String, Json)> },
    RemoveClimate { name: String },
}

/// Reads arguments, naming what's missing or the wrong shape.
struct Args<'a> {
    node: &'a Json,
    command: &'a str,
}

impl Args<'_> {
    fn has(&self, key: &str) -> bool {
        self.node.get(key).is_some_and(|v| !v.is_null())
    }
    fn string(&self, key: &str) -> R<String> {
        self.node.str_at(key).map(String::from).ok_or_else(|| format!("{} needs {key} (a string)", self.command))
    }
    fn opt_string(&self, key: &str) -> R<Option<String>> {
        if self.has(key) { self.string(key).map(Some) } else { Ok(None) }
    }
    fn number(&self, key: &str) -> R<f64> {
        match self.node.get(key).and_then(|v| v.as_num()) {
            Some(v) if v.is_finite() => Ok(v),
            _ => Err(format!("{} needs {key} (a number)", self.command)),
        }
    }
    fn opt_number(&self, key: &str) -> R<Option<f64>> {
        if self.has(key) { self.number(key).map(Some) } else { Ok(None) }
    }
    fn integer(&self, key: &str) -> R<i64> {
        let v = self.number(key)?;
        if v != v.round() {
            return Err(format!("{key} is a whole number"));
        }
        Ok(v as i64)
    }
    fn opt_bool(&self, key: &str) -> R<Option<bool>> {
        if !self.has(key) {
            return Ok(None);
        }
        self.node.get(key).and_then(|v| v.as_bool()).map(Some).ok_or_else(|| format!("{key} is true or false"))
    }
    fn strings(&self, key: &str) -> R<Vec<String>> {
        let bad = || format!("{} needs {key} (a list of ids)", self.command);
        let list = self.node.get(key).and_then(|v| v.as_array()).ok_or_else(bad)?;
        list.iter().map(|v| v.as_str().map(String::from).ok_or_else(bad)).collect()
    }
    fn spans(&self, key: &str) -> R<Option<Vec<(f64, f64)>>> {
        if !self.has(key) {
            return Ok(None);
        }
        let bad = || format!("{key} is a list of [from, to] shares of the road, 0 to 1");
        let list = self.node.get(key).and_then(|v| v.as_array()).ok_or_else(bad)?;
        list.iter()
            .map(|s| match s.numbers_of() {
                Some(v) if v.len() == 2 && 0.0 <= v[0] && v[0] < v[1] && v[1] <= 1.0 => Ok((v[0], v[1])),
                _ => Err(bad()),
            })
            .collect::<R<Vec<_>>>()
            .map(Some)
    }
    fn sectors(&self, key: &str) -> R<Option<Vec<SectorRow>>> {
        if !self.has(key) {
            return Ok(None);
        }
        let bad = || format!("{key} is a list of [from, to, surface, name?]: shares of the road from its start, 0 to 1");
        let list = self.node.get(key).and_then(|v| v.as_array()).ok_or_else(bad)?;
        list.iter()
            .map(|r| {
                let a = r.as_array().filter(|a| (3..=4).contains(&a.len())).ok_or_else(bad)?;
                let name = match a.get(3) {
                    Some(n) => Some(n.as_str().ok_or_else(bad)?.to_string()),
                    None => None,
                };
                Ok(SectorRow { from: a[0].as_num().ok_or_else(bad)?, to: a[1].as_num().ok_or_else(bad)?, surface: a[2].as_str().ok_or_else(bad)?.into(), name })
            })
            .collect::<R<Vec<_>>>()
            .map(Some)
    }
    fn point(&self, key: &str) -> R<(f64, f64)> {
        match self.node.get(key).and_then(|v| v.numbers_of()) {
            Some(v) if v.len() == 2 => Ok((v[0], v[1])),
            _ => Err(format!("{key} is [x, y] in km")),
        }
    }
    fn points(&self, key: &str, required: bool) -> R<Vec<Vec<f64>>> {
        let Some(list) = self.node.get(key).and_then(|v| v.as_array()) else {
            if required {
                return Err(format!("{} needs {key} (a list of [x, y] points in km)", self.command));
            }
            return Ok(vec![]);
        };
        list.iter()
            .map(|p| match (p.numbers_of(), p.as_array()) {
                (Some(v), Some(a)) if v.len() == a.len() && v.len() >= 2 => Ok(v),
                _ => Err(format!("each point in {key} is [x, y, …] numbers")),
            })
            .collect()
    }
    fn coast_rows(&self, key: &str) -> R<Vec<CoastRow>> {
        let Some(list) = self.node.get(key).and_then(|v| v.as_array()) else {
            return Err(format!("{} needs {key} (a list of [x, y, kind, cliff height?] points)", self.command));
        };
        list.iter()
            .map(|p| {
                let v = p.as_array().filter(|v| v.len() >= 3);
                let row = v.and_then(|v| Some((v[0].as_num()?, v[1].as_num()?, v[2].as_str()?, v.get(3).and_then(|h| h.as_num()))));
                let Some((x, y, kind, height)) = row else {
                    return Err(format!("each point in {key} is [x, y, kind] or [x, y, \"cliff\", height]"));
                };
                Ok(CoastRow { x, y, kind: kind.into(), height })
            })
            .collect()
    }
    fn pick(&self, key: &str) -> R<Pick> {
        if let Some(n) = self.node.get(key).and_then(|v| v.as_num()) {
            if n == n.round() {
                return Ok(Pick::Index(n as i64));
            }
        }
        if let Some(s) = self.node.str_at(key) {
            return Ok(swift_int(s).map(Pick::Index).unwrap_or_else(|| Pick::Name(s.into())));
        }
        Err(format!("{} needs {key} (an index or a name)", self.command))
    }
    fn road_settings(&self) -> R<RoadSettings> {
        Ok(RoadSettings {
            road_class: self.opt_string("class")?,
            radius: self.opt_number("radius")?,
            wiggle: self.opt_number("wiggle")?,
            grade: self.opt_string("grade")?,
            max_grade: self.opt_number("maxGrade")?,
            lift: self.opt_number("lift")?,
            reach: self.opt_number("reach")?,
            smoothing: self.opt_number("smoothing")?,
            patched: self.opt_bool("patched")?,
            town: self.spans("town")?,
            sunken: self.spans("sunken")?,
            sectors: self.sectors("sectors")?,
            deck: self.opt_string("deck")?,
            ..Default::default()
        })
    }
    fn region_settings(&self) -> R<RegionSettings> {
        Ok(RegionSettings {
            name: self.opt_string("name")?,
            biome: self.opt_string("biome")?,
            base: self.opt_number("base")?,
            relief: self.opt_number("relief")?,
            scale: self.opt_number("scale")?,
            forest: self.opt_number("forest")?,
            weight: self.opt_number("weight")?,
            climate: self.opt_string("climate")?,
        })
    }
    fn spot(&self) -> R<Spot> {
        if self.has("road") {
            let road = self.string("road")?;
            let fraction = self.opt_number("fraction")?.unwrap_or(0.5);
            return Ok(Spot::Road(road, fraction, self.opt_number("side")?.unwrap_or(0.0)));
        }
        if self.has("moored") {
            let p = self.point("moored")?;
            return Ok(Spot::Moored(p.0, p.1));
        }
        if self.has("point") {
            let p = self.point("point")?;
            return Ok(Spot::Point(p.0, p.1));
        }
        Err(format!("{} needs point, moored or road", self.command))
    }
    /// Unknown keys are a typo an agent should hear about.
    fn check_keys(&self, allowed: &[&str]) -> R<()> {
        for (key, _) in self.node.members().map(|m| m.as_slice()).unwrap_or(&[]) {
            if !allowed.contains(&key.as_str()) {
                return Err(format!("{} has no argument {key}; it takes {}", self.command, allowed.join(", ")));
            }
        }
        Ok(())
    }
}

/// Swift's `Int(String)`: an optional sign and decimal digits.
pub fn swift_int(s: &str) -> Option<i64> {
    let digits = s.strip_prefix(['+', '-']).unwrap_or(s);
    if digits.is_empty() || !digits.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    s.strip_prefix('+').unwrap_or(s).parse().ok()
}

impl Edit {
    /// The edit a command and its arguments spell.
    pub fn new(command: &str, args: &Json) -> R<Edit> {
        let spec = commands::named(command).filter(|c| c.kind == Kind::Edit).ok_or_else(|| format!("no edit called {command}"))?;
        let empty = Json::object(vec![]);
        let node = if args.members().is_some() { args } else { &empty };
        let a = Args { node, command: &spec.name };
        let names: Vec<&str> = spec.params.iter().map(|p| p.name.as_str()).collect();
        a.check_keys(&names)?;
        use Edit::*;
        if crate::river_edit::NAMES.contains(&spec.name.as_str()) {
            return crate::river_edit::RiverEdit::new(&spec.name, node).map(River);
        }
        if crate::map_edit::NAMES.contains(&spec.name.as_str()) {
            return crate::map_edit::MapEdit::new(&spec.name, node).map(Map);
        }
        Ok(match spec.name.as_str() {
            "add-junction" => AddJunction {
                id: a.string("id")?,
                name: a.string("name")?,
                x: a.number("x")?,
                y: a.number("y")?,
                elevation: a.opt_number("elevation")?,
            },
            "move-junction" => MoveJunction { id: a.string("junction")?, x: a.number("x")?, y: a.number("y")? },
            "rename-junction" => RenameJunction { id: a.string("junction")?, name: a.string("name")? },
            "set-junction-elevation" => {
                if args.get("elevation").is_none() {
                    return Err("set-junction-elevation needs elevation (metres, or null)".into());
                }
                SetJunctionElevation { id: a.string("junction")?, elevation: a.opt_number("elevation")? }
            }
            "remove-junction" => RemoveJunction { id: a.string("junction")? },
            "add-road" => AddRoad {
                name: a.string("name")?,
                from: a.string("from")?,
                to: a.string("to")?,
                path: a.points("path", false)?,
                settings: a.road_settings()?,
            },
            "remove-road" => RemoveRoad { name: a.string("road")? },
            "set-road" => {
                let mut s = a.road_settings()?;
                s.name = a.opt_string("name")?;
                s.from = a.opt_string("from")?;
                s.to = a.opt_string("to")?;
                SetRoad { name: a.string("road")?, settings: s }
            }
            "move-road-point" => {
                MoveRoadPoint { road: a.string("road")?, index: a.integer("index")?, x: a.number("x")?, y: a.number("y")? }
            }
            "insert-road-point" => InsertRoadPoint {
                road: a.string("road")?,
                index: a.integer("index")?,
                x: a.number("x")?,
                y: a.number("y")?,
                radius: a.opt_number("radius")?,
            },
            "remove-road-point" => RemoveRoadPoint { road: a.string("road")?, index: a.integer("index")? },
            "set-road-point" => SetRoadPoint {
                road: a.string("road")?,
                index: a.integer("index")?,
                radius: a.opt_number("radius")?,
                pin: a.opt_number("pin")?,
            },
            "add-tunnel" => AddTunnel {
                road: a.string("road")?,
                from: a.number("from")?,
                to: a.number("to")?,
                style: a.opt_string("style")?.unwrap_or_else(|| "rock".into()),
                name: a.opt_string("name")?,
            },
            "set-tunnel" => SetTunnel {
                road: a.string("road")?,
                index: a.integer("index")?,
                from: a.opt_number("from")?,
                to: a.opt_number("to")?,
                style: a.opt_string("style")?,
                name: a.opt_string("name")?,
            },
            "remove-tunnel" => RemoveTunnel { road: a.string("road")?, index: a.integer("index")? },
            "paint-region" => PaintRegion { polygon: a.points("polygon", true)?, settings: a.region_settings()? },
            "set-region" => SetRegion { pick: a.pick("region")?, settings: a.region_settings()? },
            "remove-region" => RemoveRegion { pick: a.pick("region")? },
            "move-region-point" => {
                MoveRegionPoint { pick: a.pick("region")?, index: a.integer("index")?, x: a.number("x")?, y: a.number("y")? }
            }
            "insert-region-point" => {
                InsertRegionPoint { pick: a.pick("region")?, index: a.integer("index")?, x: a.number("x")?, y: a.number("y")? }
            }
            "remove-region-point" => RemoveRegionPoint { pick: a.pick("region")?, index: a.integer("index")? },
            "set-town" => SetTown { junction: a.string("junction")?, kind: a.string("kind")?, style: a.opt_string("style")? },
            "remove-town" => RemoveTown { junction: a.string("junction")? },
            "set-centre" => {
                SetCentre { junction: a.string("junction")?, paving: a.string("paving")?, metres: a.number("metres")? }
            }
            "add-landmark" => {
                AddLandmark { kind: a.string("kind")?, name: a.string("name")?, spot: a.spot()?, heading: a.opt_number("heading")? }
            }
            "move-landmark" => MoveLandmark { pick: a.pick("landmark")?, spot: a.spot()?, heading: a.opt_number("heading")? },
            "remove-landmark" => RemoveLandmark { pick: a.pick("landmark")? },
            "set-bridge" => {
                let mut s = BridgeSettings { bridgehead: a.opt_string("bridgehead")?, ..Default::default() };
                if a.has("foot") {
                    let p = a.point("foot")?;
                    s.foot = Some(vec![p.0, p.1]);
                }
                s.heading = a.opt_number("heading")?;
                s.kind = a.opt_string("kind")?;
                s.name = a.opt_string("name")?;
                if args.get("footElevation").is_some() {
                    s.foot_elevation = Some(a.opt_number("footElevation")?);
                }
                SetBridge { island: a.string("island")?, settings: s }
            }
            "remove-bridge" => RemoveBridge { island: a.string("island")? },
            "set-hub" => SetHub { plaza: a.string("plaza")?, climbs: a.strings("climbs")? },
            "move-coast-point" => MoveCoastPoint { index: a.integer("index")?, x: a.number("x")?, y: a.number("y")? },
            "insert-coast-point" => InsertCoastPoint {
                index: a.integer("index")?,
                x: a.number("x")?,
                y: a.number("y")?,
                kind: a.string("kind")?,
                height: a.opt_number("height")?,
            },
            "remove-coast-point" => RemoveCoastPoint { index: a.integer("index")? },
            "set-coast-point" => {
                SetCoastPoint { index: a.integer("index")?, kind: a.opt_string("kind")?, height: a.opt_number("height")? }
            }
            "add-flat" => AddFlat {
                name: a.string("name")?,
                x: a.number("x")?,
                y: a.number("y")?,
                inner: a.number("inner")?,
                outer: a.number("outer")?,
                level: a.number("level")?,
            },
            "remove-flat" => RemoveFlat { pick: a.pick("flat")? },
            "add-lake" => AddLake { name: a.string("name")?, level: a.number("level")?, polygon: a.points("polygon", true)? },
            "remove-lake" => RemoveLake { pick: a.pick("lake")? },
            "add-islet" => AddIslet { name: a.string("name")?, coast: a.coast_rows("coast")? },
            "remove-islet" => RemoveIslet { pick: a.pick("islet")? },
            "add-ridge" => AddRidge { name: a.string("name")?, line: a.points("line", true)?, slope: a.number("slope")? },
            "remove-ridge" => RemoveRidge { pick: a.pick("ridge")? },
            "add-sector" => AddSector {
                road: a.string("road")?,
                sector: SectorRow { from: a.number("from")?, to: a.number("to")?, surface: a.string("surface")?, name: a.opt_string("name")? },
            },
            "remove-sector" => RemoveSector { road: a.string("road")?, index: a.integer("index")? },
            "set-extent" => SetExtent { min_x: a.number("minX")?, min_y: a.number("minY")?, max_x: a.number("maxX")?, max_y: a.number("maxY")? },
            "set-climate" => SetClimate { name: a.string("name")?, from: a.opt_string("from")?, fields: crate::climates::read(a.node)? },
            "remove-climate" => RemoveClimate { name: a.string("name")? },
            _ => return Err(format!("no edit called {command}")),
        })
    }
}
