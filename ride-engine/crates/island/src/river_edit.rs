//! River, structure, road-bridge and lake-outflow edits (spec/composites/island-editor.md, Rivers): their commands'
//! arguments read into an edit, and written back as the CLI's journal spells them.
use crate::commands::{Param, Shape, command, one_of, p, req, Command, Kind};
use crate::edit::{Pick, R};
use crate::json::Json;
use world::river::{BRIDGE_KINDS, Sides, StructureKind};

/// A river's banks as the arguments give them: anything left out takes the defaults (`world::river::Banks`).
#[derive(Clone, Debug, Default, PartialEq)]
pub struct BankArgs {
    pub freeboard: Option<f64>,
    pub crest: Option<f64>,
    pub slope: Option<f64>,
    pub inner: Option<f64>,
    pub sides: Option<String>,
}

/// A river's settings; `Some(None)` clears one (set-river's `null`).
#[derive(Clone, Debug, Default, PartialEq)]
pub struct RiverSettings {
    pub name: Option<String>,
    pub kind: Option<String>,
    pub valley: Option<Option<Vec<f64>>>,
    pub banks: Option<Option<BankArgs>>,
    pub flow: Option<Option<f64>>,
}

#[derive(Clone, Debug, PartialEq)]
pub enum RiverEdit {
    /// `level_ground` sets each point's level from the ground under it, a metre down, for sketching.
    Add { name: String, line: Vec<Vec<f64>>, level_ground: bool, settings: RiverSettings },
    Set { river: String, settings: RiverSettings },
    Remove { river: String },
    MovePoint { river: String, index: i64, x: f64, y: f64 },
    InsertPoint { river: String, index: i64, x: f64, y: f64, level: Option<f64>, width: Option<f64> },
    RemovePoint { river: String, index: i64 },
    SetPoint { river: String, index: i64, level: Option<f64>, width: Option<f64> },
    AddStructure { river: String, at: f64, kind: String, name: String, chamber: Option<Vec<f64>> },
    RemoveStructure { river: String, index: i64 },
    /// `kind` "none" drops the road's bridge over that water back to the default.
    SetRoadBridge { road: String, water: String, kind: Option<String>, clearance: Option<f64> },
    SetLakeOutflow { lake: Pick, river: Option<String> },
    SetLakeShore { lake: Pick, natural: bool },
}

fn river_settings() -> Vec<Param> {
    use Shape::*;
    vec![
        p("kind", one_of(&["river", "canal"]), "river (its bed deepens with its width) or canal (a 1.2 m bed)."),
        p("valley", NullableNumbers, "[floor m, side m]: the valley floor either side of the water and how far its sides reach, for a river cut into high ground; null for none."),
        p("banks", Banks, "Water held above the land: {freeboard: crest above the water m (1.4), crest: its width m (4), slope: land side 1:n (3), inner: water side 1:n (2), sides: both|left|right of the line as it runs}; null for a channel cut into the ground."),
        p("flow", NullableNumber, "Metres a second down the line (negative: against it), drawn on the water; null or 0 for still water."),
    ]
}

pub fn commands() -> Vec<Command> {
    use Kind::Edit as E;
    use Shape::*;
    let river = || req("river", String, "The river's name.");
    vec![
        command("add-river", E, "Add a river or canal along a centreline: mountain brooks falling in their valleys to canals raised above a polder behind dykes.", {
            let mut v = vec![
                req("name", String, "A unique name."),
                req("line", Path, "Its centreline, upstream first: [[x, y, level m, width m], …] km and metres; with level=ground, [x, y, width m] or [x, y, anything, width m]."),
                p("level", one_of(&["ground"]), "ground: each point's water level a metre under the ground there, for sketching."),
            ];
            v.extend(river_settings());
            v
        }),
        command("set-river", E, "Change a river's name, kind, valley, banks or flow (null clears valley, banks or flow).", {
            let mut v = vec![river(), p("name", String, "A new name.")];
            v.extend(river_settings());
            v
        }),
        command("remove-river", E, "Remove a river, with the lake outflows and road bridges naming it.", vec![river()]),
        command("move-river-point", E, "Drag one of a river's points.", vec![
            river(), req("index", Integer, "The point's index along its line, from 0."),
            req("x", Number, "New km east."), req("y", Number, "New km north."),
        ]),
        command("insert-river-point", E, "Add a point to a river's line before index (index = count appends); its level and width default to its neighbours'.", vec![
            river(), req("index", Integer, "Where along its line, from 0."),
            req("x", Number, "km east."), req("y", Number, "km north."),
            p("level", Number, "The water's level there, metres."), p("width", Number, "The water's width there, metres."),
        ]),
        command("remove-river-point", E, "Remove a point from a river's line (it keeps two).", vec![
            river(), req("index", Integer, "The point's index."),
        ]),
        command("set-river-point", E, "Set the water's level or width at one of a river's points.", vec![
            river(), req("index", Integer, "The point's index."),
            p("level", Number, "The water's level, metres."), p("width", Number, "The water's width, metres."),
        ]),
        command("add-structure", E, "Put a lock, sluice, weir or pont on a river where its level steps or it's crossed.", vec![
            river(),
            req("at", Number, "Where along its line: a point index plus a share toward the next (2.5: halfway from point 2 to 3)."),
            req("kind", one_of(&StructureKind::NAMES), "lock (a chamber with gates), sluice (a gate between piers), weir (a sill the water falls over) or pont (a ferry's landing)."),
            req("name", String, "Its name."),
            p("chamber", Point, "A lock's chamber, [length m, width m] (40 by 7 if unset)."),
        ]),
        command("remove-structure", E, "Remove a river's structure.", vec![river(), req("index", Integer, "Its index in the river's structures.")]),
        command("set-road-bridge", E, "Choose the kind and clearance of a road's bridge over a river (stone at the usual clearance if unset).", vec![
            req("road", String, "The road's name."), req("water", String, "The river it crosses."),
            p("kind", one_of(&[BRIDGE_KINDS.as_slice(), &["none"]].concat()), "stone, fixed, bascule or wooden; none drops it back to the default."),
            p("clearance", Number, "Metres from the water to the deck (rowing needs 1.5)."),
        ]),
        command("set-lake-outflow", E, "Name the river draining a lake (its first point must sit at the lake's level), or null for none.", vec![
            req("lake", Pick, "The lake's index or name."), req("river", NullableString, "The river's name, or null."),
        ]),
        command("set-lake-shore", E, "Give a lake a natural shore (wandering in slow curves, the ground calm and shelving into reed beds) or its drawn one.", vec![
            req("lake", Pick, "The lake's index or name."), req("natural", Boolean, "true for a natural shore, false for the drawn outline."),
        ]),
    ]
}

pub const NAMES: [&str; 12] = [
    "add-river", "set-river", "remove-river", "move-river-point", "insert-river-point", "remove-river-point", "set-river-point",
    "add-structure", "remove-structure", "set-road-bridge", "set-lake-outflow", "set-lake-shore",
];

fn lake(a: &Json, command: &str) -> R<Pick> {
    Ok(match a.get("lake") {
        Some(v) if v.as_num().is_some_and(|n| n == n.round()) => Pick::Index(v.as_num().unwrap_or(0.0) as i64),
        Some(v) if v.as_str().is_some() => {
            let s = v.as_str().unwrap_or_default();
            crate::edit::swift_int(s).map(Pick::Index).unwrap_or_else(|| Pick::Name(s.into()))
        }
        _ => return Err(format!("{command} needs lake (an index or a name)")),
    })
}

fn string(a: &Json, key: &str, command: &str) -> R<String> {
    a.str_at(key).map(String::from).ok_or_else(|| format!("{command} needs {key} (a string)"))
}

fn has(a: &Json, key: &str) -> bool {
    a.get(key).is_some()
}

fn opt_string(a: &Json, key: &str, command: &str) -> R<Option<String>> {
    match a.get(key) {
        None => Ok(None),
        Some(v) if v.is_null() => Ok(None),
        Some(_) => string(a, key, command).map(Some),
    }
}

fn number(a: &Json, key: &str, command: &str) -> R<f64> {
    match a.get(key).and_then(Json::as_num) {
        Some(v) if v.is_finite() => Ok(v),
        _ => Err(format!("{command} needs {key} (a number)")),
    }
}

fn opt_number(a: &Json, key: &str, command: &str) -> R<Option<f64>> {
    match a.get(key) {
        None => Ok(None),
        Some(v) if v.is_null() => Ok(None),
        Some(_) => number(a, key, command).map(Some),
    }
}

/// A setting that may be cleared: absent leaves it, null clears it.
fn clearable<T>(a: &Json, key: &str, read: impl FnOnce(&Json) -> R<T>) -> R<Option<Option<T>>> {
    match a.get(key) {
        None => Ok(None),
        Some(v) if v.is_null() => Ok(Some(None)),
        Some(v) => read(v).map(|t| Some(Some(t))),
    }
}

fn integer(a: &Json, key: &str, command: &str) -> R<i64> {
    let v = number(a, key, command)?;
    if v != v.round() {
        return Err(format!("{key} is a whole number"));
    }
    Ok(v as i64)
}

fn banks(v: &Json) -> R<BankArgs> {
    let known = ["freeboard", "crest", "slope", "inner", "sides"];
    for (k, _) in v.members().ok_or("banks is an object: {freeboard, crest, slope, inner, sides}")? {
        if !known.contains(&k.as_str()) {
            return Err(format!("banks has no {k}; it takes {}", known.join(", ")));
        }
    }
    let n = |k: &str| opt_number(v, k, "banks");
    let sides = opt_string(v, "sides", "banks")?;
    if let Some(s) = sides.as_ref().filter(|s| Sides::named(s).is_none()) {
        return Err(format!("banks' sides are both, left or right, not {s}"));
    }
    Ok(BankArgs { freeboard: n("freeboard")?, crest: n("crest")?, slope: n("slope")?, inner: n("inner")?, sides })
}

fn settings(a: &Json, command: &str) -> R<RiverSettings> {
    Ok(RiverSettings {
        name: None,
        kind: opt_string(a, "kind", command)?,
        valley: clearable(a, "valley", |v| v.numbers_of().filter(|n| n.len() == 2).ok_or_else(|| "valley is [floor m, side m]".to_string()))?,
        banks: clearable(a, "banks", banks)?,
        flow: clearable(a, "flow", |v| v.as_num().filter(|f| f.is_finite()).ok_or_else(|| "flow is metres a second".to_string()))?,
    })
}

fn line(a: &Json, command: &str) -> R<Vec<Vec<f64>>> {
    let list = a.get("line").and_then(Json::as_array).ok_or_else(|| format!("{command} needs line ([[x, y, level, width], …])"))?;
    list.iter().map(|p| p.numbers_of().filter(|v| v.len() >= 3 && v.len() <= 4).ok_or_else(|| "each point in line is [x, y, level, width] numbers".to_string())).collect()
}

impl RiverEdit {
    pub fn new(command: &str, a: &Json) -> R<RiverEdit> {
        use RiverEdit::*;
        let c = command;
        Ok(match command {
            "add-river" => {
                let level_ground = match a.str_at("level") {
                    None => false,
                    Some("ground") => true,
                    Some(o) => return Err(format!("level is ground, not {o}")),
                };
                Add { name: string(a, "name", c)?, line: line(a, c)?, level_ground, settings: settings(a, c)? }
            }
            "set-river" => {
                let mut s = settings(a, c)?;
                s.name = opt_string(a, "name", c)?;
                Set { river: string(a, "river", c)?, settings: s }
            }
            "remove-river" => Remove { river: string(a, "river", c)? },
            "move-river-point" => MovePoint { river: string(a, "river", c)?, index: integer(a, "index", c)?, x: number(a, "x", c)?, y: number(a, "y", c)? },
            "insert-river-point" => InsertPoint {
                river: string(a, "river", c)?,
                index: integer(a, "index", c)?,
                x: number(a, "x", c)?,
                y: number(a, "y", c)?,
                level: opt_number(a, "level", c)?,
                width: opt_number(a, "width", c)?,
            },
            "remove-river-point" => RemovePoint { river: string(a, "river", c)?, index: integer(a, "index", c)? },
            "set-river-point" => SetPoint { river: string(a, "river", c)?, index: integer(a, "index", c)?, level: opt_number(a, "level", c)?, width: opt_number(a, "width", c)? },
            "add-structure" => AddStructure {
                river: string(a, "river", c)?,
                at: number(a, "at", c)?,
                kind: string(a, "kind", c)?,
                name: string(a, "name", c)?,
                chamber: a.get("chamber").filter(|v| !v.is_null()).map(|v| v.numbers_of().filter(|n| n.len() == 2).ok_or("chamber is [length m, width m]")).transpose()?,
            },
            "remove-structure" => RemoveStructure { river: string(a, "river", c)?, index: integer(a, "index", c)? },
            "set-road-bridge" => SetRoadBridge {
                road: string(a, "road", c)?,
                water: string(a, "water", c)?,
                kind: opt_string(a, "kind", c)?,
                clearance: opt_number(a, "clearance", c)?,
            },
            "set-lake-outflow" => {
                if !has(a, "river") {
                    return Err("set-lake-outflow needs river (a name, or null)".into());
                }
                SetLakeOutflow { lake: lake(a, c)?, river: opt_string(a, "river", c)? }
            }
            "set-lake-shore" => {
                let natural = a.get("natural").and_then(|v| v.as_bool()).ok_or("set-lake-shore needs natural (true or false)")?;
                SetLakeShore { lake: lake(a, c)?, natural }
            }
            _ => return Err(format!("no edit called {command}")),
        })
    }

    pub fn command(&self) -> &'static str {
        use RiverEdit::*;
        NAMES[match self {
            Add { .. } => 0,
            Set { .. } => 1,
            Remove { .. } => 2,
            MovePoint { .. } => 3,
            InsertPoint { .. } => 4,
            RemovePoint { .. } => 5,
            SetPoint { .. } => 6,
            AddStructure { .. } => 7,
            RemoveStructure { .. } => 8,
            SetRoadBridge { .. } => 9,
            SetLakeOutflow { .. } => 10,
            SetLakeShore { .. } => 11,
        }]
    }

    pub fn args(&self) -> Json {
        use RiverEdit::*;
        let mut o = Json::object(vec![]);
        let s = |v: &str| Json::str(v);
        let num = |v: f64| Json::num(v);
        let write_settings = |o: &mut Json, st: &RiverSettings| {
            if let Some(n) = &st.name {
                o.put("name", s(n));
            }
            if let Some(k) = &st.kind {
                o.put("kind", s(k));
            }
            if let Some(v) = &st.valley {
                o.put("valley", v.as_ref().map_or_else(Json::null, |v| Json::numbers(v)));
            }
            if let Some(b) = &st.banks {
                o.put("banks", b.as_ref().map_or_else(Json::null, bank_json));
            }
            if let Some(f) = &st.flow {
                o.put("flow", f.map_or_else(Json::null, Json::num));
            }
        };
        match self {
            Add { name, line, level_ground, settings } => {
                o.put("name", s(name));
                o.put("line", Json::array(line.iter().map(|p| Json::numbers(p)).collect()));
                if *level_ground {
                    o.put("level", s("ground"));
                }
                write_settings(&mut o, settings);
            }
            Set { river, settings } => {
                o.put("river", s(river));
                write_settings(&mut o, settings);
            }
            Remove { river } => o.put("river", s(river)),
            MovePoint { river, index, x, y } => {
                o.put("river", s(river));
                o.put("index", num(*index as f64));
                o.put("x", num(*x));
                o.put("y", num(*y));
            }
            InsertPoint { river, index, x, y, level, width } => {
                o.put("river", s(river));
                o.put("index", num(*index as f64));
                o.put("x", num(*x));
                o.put("y", num(*y));
                o.set("level", level.map(Json::num));
                o.set("width", width.map(Json::num));
            }
            RemovePoint { river, index } | RemoveStructure { river, index } => {
                o.put("river", s(river));
                o.put("index", num(*index as f64));
            }
            SetPoint { river, index, level, width } => {
                o.put("river", s(river));
                o.put("index", num(*index as f64));
                o.set("level", level.map(Json::num));
                o.set("width", width.map(Json::num));
            }
            AddStructure { river, at, kind, name, chamber } => {
                o.put("river", s(river));
                o.put("at", num(*at));
                o.put("kind", s(kind));
                o.put("name", s(name));
                o.set("chamber", chamber.as_ref().map(|c| Json::numbers(c)));
            }
            SetRoadBridge { road, water, kind, clearance } => {
                o.put("road", s(road));
                o.put("water", s(water));
                o.set("kind", kind.as_ref().map(|k| s(k)));
                o.set("clearance", clearance.map(Json::num));
            }
            SetLakeOutflow { lake, river } => {
                o.put(
                    "lake",
                    match lake {
                        Pick::Index(i) => num(*i as f64),
                        Pick::Name(n) => s(n),
                    },
                );
                o.put("river", river.as_ref().map_or_else(Json::null, |r| s(r)));
            }
            SetLakeShore { lake, natural } => {
                o.put(
                    "lake",
                    match lake {
                        Pick::Index(i) => num(*i as f64),
                        Pick::Name(n) => s(n),
                    },
                );
                o.put("natural", Json::bool(*natural));
            }
        }
        o
    }
}

/// Banks as `aeolia.json` writes them: only what's set, in a fixed order.
pub fn bank_json(b: &BankArgs) -> Json {
    let mut pairs = vec![];
    for (k, v) in [("freeboard", b.freeboard), ("crest", b.crest), ("slope", b.slope), ("inner", b.inner)] {
        if let Some(v) = v {
            pairs.push((k, Json::num(v)));
        }
    }
    if let Some(sides) = &b.sides {
        pairs.push(("sides", Json::str(sides)));
    }
    Json::object(pairs)
}
