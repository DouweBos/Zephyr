//! Aeolia as authored in `aeolia.json` (spec/composites/aeolia-world-design.md). Positions in kilometres (x east,
//! y north); heights, widths and radii in metres. Decoded with the same required and optional keys as ZephyrKit.

use crate::road::RoadClass;
use serde_json::Value;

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
}

#[derive(Clone, Debug)]
pub struct Ridge {
    pub name: String,
    pub slope: f64,
    pub line: Vec<Vec<f64>>,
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
}

#[derive(Clone, Debug)]
pub struct Lake {
    pub name: String,
    pub level: f64,
    pub polygon: Vec<Vec<f64>>,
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
    pub patched: bool,
    pub follow: Option<Follow>,
}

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

#[derive(Clone, Debug)]
pub struct AeoliaDesign {
    pub coast: Vec<CoastPoint>,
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
}

pub const DEFAULT_MAX_GRADE: f64 = 0.10;
pub const DEFAULT_SMOOTHING: i64 = 20;

type R<T> = Result<T, String>;

fn get<'a>(o: &'a Value, key: &str, at: &str) -> R<&'a Value> {
    match o.get(key) {
        Some(v) if !v.is_null() => Ok(v),
        _ => Err(format!("{at}: missing {key}")),
    }
}
fn opt<'a>(o: &'a Value, key: &str) -> Option<&'a Value> {
    o.get(key).filter(|v| !v.is_null())
}
fn num(v: &Value, at: &str) -> R<f64> {
    v.as_f64().ok_or_else(|| format!("{at}: expected a number"))
}
fn string(v: &Value, at: &str) -> R<String> {
    v.as_str().map(str::to_owned).ok_or_else(|| format!("{at}: expected a string"))
}
fn array<'a>(v: &'a Value, at: &str) -> R<&'a Vec<Value>> {
    v.as_array().ok_or_else(|| format!("{at}: expected an array"))
}
fn numbers(v: &Value, at: &str) -> R<Vec<f64>> {
    array(v, at)?.iter().map(|n| num(n, at)).collect()
}
fn points(v: &Value, at: &str) -> R<Vec<Vec<f64>>> {
    array(v, at)?.iter().map(|p| numbers(p, at)).collect()
}
fn opt_num(o: &Value, key: &str, at: &str) -> R<Option<f64>> {
    opt(o, key).map(|v| num(v, &format!("{at}.{key}"))).transpose()
}
fn opt_str(o: &Value, key: &str, at: &str) -> R<Option<String>> {
    opt(o, key).map(|v| string(v, &format!("{at}.{key}"))).transpose()
}
fn list<T>(o: &Value, key: &str, f: impl Fn(&Value, &str) -> R<T>) -> R<Vec<T>> {
    array(get(o, key, "design")?, key)?.iter().enumerate().map(|(i, v)| f(v, &format!("{key}[{i}]"))).collect()
}
fn object<'a>(v: &'a Value, at: &str) -> R<&'a Value> {
    if v.is_object() { Ok(v) } else { Err(format!("{at}: expected an object")) }
}
fn integer(v: &Value, at: &str) -> R<i64> {
    match v.as_f64() {
        Some(n) if n == n.trunc() => Ok(n as i64),
        _ => Err(format!("{at}: expected a whole number")),
    }
}

fn region(v: &Value, at: &str) -> R<Region> {
    object(v, at)?;
    let biome = string(get(v, "biome", at)?, at)?;
    Ok(Region {
        name: opt_str(v, "name", at)?.unwrap_or_default(),
        biome: Biome::named(&biome).ok_or_else(|| format!("{at}: no biome {biome}"))?,
        base: num(get(v, "base", at)?, at)?,
        relief: num(get(v, "relief", at)?, at)?,
        scale: num(get(v, "scale", at)?, at)?,
        forest: num(get(v, "forest", at)?, at)?,
        polygon: opt(v, "polygon").map(|p| points(p, at)).transpose()?.unwrap_or_default(),
        weight: opt_num(v, "weight", at)?.unwrap_or(1.0),
    })
}

fn road(v: &Value, at: &str) -> R<RoadPlan> {
    object(v, at)?;
    let class = opt_str(v, "class", at)?;
    let road_class = match class {
        Some(c) => RoadClass::named(&c).ok_or_else(|| format!("{at}: no road class {c}"))?,
        None => RoadClass::Boulevard,
    };
    let grade = match opt_str(v, "grade", at)?.as_deref() {
        None | Some("follow") => Grade::Follow,
        Some("steady") => Grade::Steady,
        Some(g) => return Err(format!("{at}: no grade {g}")),
    };
    let mut sectors = vec![];
    if let Some(rows) = opt(v, "sectors").and_then(Value::as_array) {
        for row in rows {
            let row = array(row, at)?;
            if row.len() < 3 {
                return Err(format!("{at}: a sector is [from, to, surface, name?]"));
            }
            sectors.push(Sector {
                from: num(&row[0], at)?,
                to: num(&row[1], at)?,
                surface: string(&row[2], at)?,
                name: row.get(3).map(|n| string(n, at)).transpose()?,
            });
        }
    }
    let follow = match opt(v, "follow") {
        Some(f) => {
            object(f, at)?;
            Some(Follow {
                coast: opt_num(f, "coast", at)?,
                river: opt_str(f, "river", at)?,
                offset: opt_num(f, "offset", at)?,
            })
        }
        None => None,
    };
    Ok(RoadPlan {
        name: string(get(v, "name", at)?, at)?,
        from: string(get(v, "from", at)?, at)?,
        to: string(get(v, "to", at)?, at)?,
        path: opt(v, "path").map(|p| points(p, at)).transpose()?.unwrap_or_default(),
        radius: opt_num(v, "radius", at)?.unwrap_or(200.0),
        wiggle: opt_num(v, "wiggle", at)?.unwrap_or(0.0),
        road_class,
        grade,
        max_grade: opt_num(v, "maxGrade", at)?.unwrap_or(DEFAULT_MAX_GRADE),
        smoothing: opt(v, "smoothing").map(|s| integer(s, at)).transpose()?.unwrap_or(DEFAULT_SMOOTHING),
        lift: opt_num(v, "lift", at)?.unwrap_or(0.0),
        reach: opt_num(v, "reach", at)?,
        sectors,
        patched: opt(v, "patched").map(|b| b.as_bool().ok_or(format!("{at}: patched is true or false"))).transpose()?.unwrap_or(false),
        follow,
    })
}

impl AeoliaDesign {
    pub fn parse(text: &str) -> R<Self> {
        let v: Value = serde_json::from_str(text).map_err(|e| e.to_string())?;
        Self::from_value(&v)
    }

    pub fn from_value(v: &Value) -> R<Self> {
        object(v, "design")?;
        let coast = list(v, "coast", |p, at| {
            let p = array(p, at)?;
            if p.len() < 3 {
                return Err(format!("{at}: a coast point is [x, y, kind, height?]"));
            }
            let kind = match string(&p[2], at)?.as_str() {
                "beach" => CoastKind::Beach,
                "cliff" => CoastKind::Cliff,
                "dyke" => CoastKind::Dyke,
                "dune" => CoastKind::Dune,
                "flat" => CoastKind::Flat,
                k => return Err(format!("{at}: no coast kind {k}")),
            };
            Ok(CoastPoint { x: num(&p[0], at)?, y: num(&p[1], at)?, kind, height: p.get(3).map(|h| num(h, at)).transpose()?.unwrap_or(0.0) })
        })?;
        let towns = list(v, "towns", |row, at| array(row, at)?.iter().map(|s| string(s, at)).collect())?;
        let centres = list(v, "centres", |row, at| {
            let row = array(row, at)?;
            if row.len() < 3 {
                return Err(format!("{at}: a centre is [junction, paving, metres]"));
            }
            Ok(Centre { junction: string(&row[0], at)?, paving: string(&row[1], at)?, metres: num(&row[2], at)? })
        })?;
        let street = |s: &Value, at: &str| -> R<Street> {
            let kind = string(get(s, "kind", at)?, at)?;
            Ok(Street {
                road: string(get(s, "road", at)?, at)?,
                from: num(get(s, "from", at)?, at)?,
                to: num(get(s, "to", at)?, at)?,
                side: integer(get(s, "side", at)?, at)?,
                kind: TownKind::named(&kind).ok_or_else(|| format!("{at}: no town kind {kind}"))?,
            })
        };
        let bridge = |b: &Value, at: &str| -> R<BridgePlan> {
            let kind = string(get(b, "kind", at)?, at)?;
            Ok(BridgePlan {
                island: string(get(b, "island", at)?, at)?,
                bridgehead: string(get(b, "bridgehead", at)?, at)?,
                kind: BridgeKind::named(&kind).ok_or_else(|| format!("{at}: no bridge kind {kind}"))?,
                name: string(get(b, "name", at)?, at)?,
                foot: numbers(get(b, "foot", at)?, at)?,
                heading: num(get(b, "heading", at)?, at)?,
                foot_elevation: opt_num(b, "footElevation", at)?,
            })
        };
        Ok(Self {
            coast,
            default: region(get(v, "default", "design")?, "default")?,
            regions: list(v, "regions", region)?,
            ridges: list(v, "ridges", |r, at| {
                Ok(Ridge { name: string(get(r, "name", at)?, at)?, slope: num(get(r, "slope", at)?, at)?, line: points(get(r, "line", at)?, at)? })
            })?,
            flats: list(v, "flats", |f, at| {
                Ok(Flat {
                    name: string(get(f, "name", at)?, at)?,
                    x: num(get(f, "x", at)?, at)?,
                    y: num(get(f, "y", at)?, at)?,
                    inner: num(get(f, "inner", at)?, at)?,
                    outer: num(get(f, "outer", at)?, at)?,
                    level: num(get(f, "level", at)?, at)?,
                })
            })?,
            rivers: list(v, "rivers", |r, at| {
                let canal = match opt_str(r, "kind", at)?.as_deref() {
                    None | Some("river") => false,
                    Some("canal") => true,
                    Some(k) => return Err(format!("{at}: no river kind {k}")),
                };
                Ok(River {
                    name: string(get(r, "name", at)?, at)?,
                    canal,
                    valley: opt(r, "valley").map(|x| numbers(x, at)).transpose()?.unwrap_or_default(),
                    line: points(get(r, "line", at)?, at)?,
                })
            })?,
            lakes: list(v, "lakes", |l, at| {
                Ok(Lake { name: string(get(l, "name", at)?, at)?, level: num(get(l, "level", at)?, at)?, polygon: points(get(l, "polygon", at)?, at)? })
            })?,
            clearings: points(get(v, "clearings", "design")?, "clearings")?,
            junctions: list(v, "junctions", |j, at| {
                Ok(JunctionPlan {
                    id: string(get(j, "id", at)?, at)?,
                    name: string(get(j, "name", at)?, at)?,
                    x: num(get(j, "x", at)?, at)?,
                    y: num(get(j, "y", at)?, at)?,
                    elevation: opt_num(j, "elevation", at)?,
                })
            })?,
            roads: list(v, "roads", road)?,
            centres,
            towns,
            streets: match opt(v, "streets") {
                Some(_) => list(v, "streets", street)?,
                None => vec![],
            },
            landmarks: list(v, "landmarks", |l, at| {
                Ok(LandmarkPlan {
                    kind: string(get(l, "kind", at)?, at)?,
                    name: string(get(l, "name", at)?, at)?,
                    point: opt(l, "point").map(|p| numbers(p, at)).transpose()?,
                    moored: opt(l, "moored").map(|p| numbers(p, at)).transpose()?,
                    heading: opt_num(l, "heading", at)?,
                    road: opt_str(l, "road", at)?,
                    fraction: opt_num(l, "fraction", at)?,
                    side: opt_num(l, "side", at)?,
                })
            })?,
            bridges: match opt(v, "bridges") {
                Some(_) => list(v, "bridges", bridge)?,
                None => vec![],
            },
        })
    }

    /// The towns the design names, by junction; rows with an unknown kind are left out, as the world leaves them.
    pub fn town_list(&self) -> Vec<(String, TownKind)> {
        self.towns.iter().filter(|r| r.len() > 1).filter_map(|r| TownKind::named(&r[1]).map(|k| (r[0].clone(), k))).collect()
    }
}
