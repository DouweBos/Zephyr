//! Climates in the editor (spec/composites/aeolia-climates.md): a region's `climate`, the design's own profiles under
//! `climates` (set from the library's and changed field by field), their queries and their validation.
use crate::commands::{Param, Shape, p, req};
use crate::edit::R;
use crate::editor::{Editor, decode};
use crate::json::Json;
use crate::validation::Issue;
use world::climate::{Climate, Climates, TEMPERATE, library};

#[derive(Clone, Copy)]
enum Field {
    Text,
    Colour,
    Number,
    MaybeNumber,
    Names,
}

/// Each `set-climate` argument: its name, where it sits in a profile, its shape and what it is.
const FIELDS: &[(&str, &[&str], Field, &str)] = &[
    ("label", &["label"], Field::Text, "Its name for people, e.g. Riviera."),
    ("grass", &["grass"], Field::Colour, "Grass, #rrggbb."),
    ("dry", &["dry"], Field::Colour, "Dry grass, #rrggbb."),
    ("soil", &["soil"], Field::Colour, "Bare soil, #rrggbb."),
    ("rock", &["rock"], Field::Colour, "Rock, #rrggbb."),
    ("sand", &["sand"], Field::Colour, "Sand and beaches, #rrggbb."),
    ("aridity", &["aridity"], Field::Number, "How much bare soil shows between the grass, 0 to 1."),
    ("outcrops", &["outcrops"], Field::Number, "How much open ground is bare rock in the rock colour (limestone, lava fields), 0 to 1."),
    ("stand", &["stand"], Field::Number, "How far its woods close into stands with their crowns touching (a pineta), 0 to 1."),
    ("snowline", &["snowline"], Field::MaybeNumber, "Metres above which snow lies; null for none."),
    ("blend", &["blend"], Field::Number, "Metres either side of a region's edge it blends over (700 by default)."),
    ("fog", &["air", "fog"], Field::Number, "Fog added to the forecast's, 0 to 1."),
    ("fogTop", &["air", "fogTop"], Field::Number, "Metres its fog lies below, clear above (coastal fog banks); 0 for every height."),
    ("clouds", &["air", "clouds"], Field::Number, "Cloud cover added to the forecast's, -1 to 1."),
    ("drizzle", &["air", "drizzle"], Field::Number, "Rain added under cloud, 0 to 1."),
    ("rain", &["air", "rain"], Field::Number, "The forecast's rain times this (0.15 holds most off)."),
    ("sun", &["air", "sun"], Field::Number, "The sun's strength times this."),
    ("haze", &["air", "haze"], Field::Number, "The haze's density times this."),
    ("shimmer", &["air", "shimmer"], Field::Number, "Heat shimmer over far level ground in clear daylight, 0 to 1."),
    ("gust", &["air", "gust"], Field::Number, "The wind's visible strength times this."),
    ("warmth", &["grade", "warmth"], Field::Number, "The grade toward amber (positive) or blue (negative), -1 to 1."),
    ("saturation", &["grade", "saturation"], Field::Number, "The grade's saturation, 1 unchanged."),
    ("contrast", &["grade", "contrast"], Field::Number, "The grade's contrast, 1 unchanged."),
    ("broadleaf", &["species", "broadleaf"], Field::Names, "Tree models for broadleaf spots, e.g. [\"olive_0\"]; [] grows none."),
    ("conifer", &["species", "conifer"], Field::Names, "Tree models for conifer spots; [] grows none."),
    ("shrub", &["species", "shrub"], Field::Names, "Models for shrubs; [] grows none."),
    ("birds", &["ambience", "birds"], Field::Number, "The sound bed's birds, 0 to 1."),
    ("city", &["ambience", "city"], Field::Number, "Traffic and the street's hum, 0 to 1."),
    ("insects", &["ambience", "insects"], Field::Number, "Insects and cicadas, 0 to 1."),
    ("frogs", &["ambience", "frogs"], Field::Number, "Frogs, 0 to 1."),
    ("water", &["ambience", "water"], Field::Number, "Water: surf, streams, waterfalls, 0 to 1."),
    ("wind", &["ambience", "wind"], Field::Number, "Wind, 0 to 1."),
];

/// `set-climate`'s arguments.
pub fn params() -> Vec<Param> {
    let mut out = vec![
        req("name", Shape::String, "The climate's name: lowercase letters, digits and dashes. A library climate's name overrides it."),
        p("from", Shape::String, "Start a new climate from this one's profile (a library climate or one of the design's)."),
    ];
    out.extend(FIELDS.iter().map(|(name, _, field, summary)| {
        let shape = match field {
            Field::Text | Field::Colour => Shape::String,
            Field::Number => Shape::Number,
            Field::MaybeNumber => Shape::NullableNumber,
            Field::Names => Shape::Strings,
        };
        p(name, shape, summary)
    }));
    out
}

/// The profile fields given, in `FIELDS` order, each checked for its shape.
pub fn read(node: &Json) -> R<Vec<(String, Json)>> {
    let mut out = vec![];
    for (name, _, field, _) in FIELDS {
        let Some(v) = node.get(name) else { continue };
        let ok = match field {
            Field::Text => v.as_str().is_some(),
            Field::Colour => v.as_str().is_some_and(|s| world::climate::Colour::parse(s).is_some()),
            Field::Number => v.as_num().is_some_and(f64::is_finite),
            Field::MaybeNumber => v.is_null() || v.as_num().is_some_and(f64::is_finite),
            Field::Names => v.as_array().is_some_and(|a| a.iter().all(|s| s.as_str().is_some())),
        };
        if !ok {
            let want = match field {
                Field::Text => "a string",
                Field::Colour => "a colour like #6f8f3a",
                Field::Number => "a number",
                Field::MaybeNumber => "a number or null",
                Field::Names => "a list of tree model names",
            };
            return Err(format!("{name} is {want}"));
        }
        out.push((name.to_string(), v.clone()));
    }
    Ok(out)
}

fn to_json(c: &Climate) -> Json {
    Json::parse(&serde_json::to_string(c).expect("climates serialise")).expect("serde writes JSON")
}

fn from_json(j: &Json) -> R<Climate> {
    serde_json::from_value(j.to_serde()).map_err(|e| e.to_string())
}

/// The profiles the design can use, as the engine resolves them.
fn resolved(doc: &Json) -> R<Climates> {
    Ok(Climates::of(&decode(doc)?))
}

/// A region's climate must be one the design can use; temperate is written as no climate at all.
pub fn check_region(climate: Option<&str>, doc: &Json) -> R<()> {
    let Some(name) = climate.filter(|n| *n != TEMPERATE && !n.is_empty()) else { return Ok(()) };
    let climates = resolved(doc)?;
    if climates.index(name).is_none() {
        let names: Vec<&str> = climates.list.iter().map(|c| c.name.as_str()).collect();
        return Err(format!("no climate called {name}: {}", names.join(", ")));
    }
    Ok(())
}

/// Sets a design climate, from its own profile, `from`'s or the library's of the same name, then the fields given.
pub fn set(name: &str, from: Option<&str>, fields: &[(String, Json)], doc: &mut Json) -> R<()> {
    if name == TEMPERATE {
        return Err("temperate is today's look and stays as it is; make a climate of your own instead".into());
    }
    let own: Vec<Json> = doc.get("climates").and_then(|c| c.as_array()).cloned().unwrap_or_default();
    let at = own.iter().position(|c| c.str_at("name") == Some(name));
    let climates = resolved(doc)?;
    let mut profile = match (at, from) {
        (_, Some(f)) => {
            let base = climates.named(f).ok_or_else(|| format!("no climate called {f} to start from"))?;
            let mut c = base.clone();
            c.name = name.to_string();
            to_json(&c)
        }
        (Some(i), None) => own[i].clone(),
        (None, None) => match library().iter().find(|c| c.name == name) {
            Some(c) => to_json(c),
            None => return Err(format!("{name} is a new climate: give from= to start it from one")),
        },
    };
    for (key, value) in fields {
        let (_, path, _, _) = FIELDS.iter().find(|f| f.0 == key).ok_or_else(|| format!("no climate field {key}"))?;
        if path.len() == 1 {
            profile.put(path[0], value.clone());
        } else {
            let mut inner = profile.get(path[0]).cloned().unwrap_or_else(|| Json::object(vec![]));
            inner.put(path[1], value.clone());
            profile.put(path[0], inner);
        }
    }
    let climate = from_json(&profile).map_err(|e| format!("{name}: {e}"))?;
    let problems = climate.problems();
    if !problems.is_empty() {
        return Err(format!("{name}: {}", problems.join("; ")));
    }
    let mut list = own;
    match at {
        Some(i) => list[i] = profile,
        None => list.push(profile),
    }
    doc.put("climates", Json::array(list));
    Ok(())
}

/// Removes a design climate; a library climate of the same name takes its place. One a region uses and the library
/// lacks can't go.
pub fn remove(name: &str, doc: &mut Json) -> R<()> {
    let own: Vec<Json> = doc.get("climates").and_then(|c| c.as_array()).cloned().unwrap_or_default();
    let at = own.iter().position(|c| c.str_at("name") == Some(name)).ok_or_else(|| format!("the design has no climate called {name}"))?;
    let in_library = library().iter().any(|c| c.name == name);
    let users = users(name, doc);
    if !in_library && !users.is_empty() {
        return Err(format!("{name} is used by {}: give them another climate first", users.join(", ")));
    }
    let mut list = own;
    list.remove(at);
    doc.set("climates", if list.is_empty() { None } else { Some(Json::array(list)) });
    Ok(())
}

fn users(name: &str, doc: &Json) -> Vec<String> {
    let regions = doc.get("regions").and_then(|r| r.as_array()).cloned().unwrap_or_default();
    regions.iter().filter(|r| r.str_at("climate") == Some(name)).map(|r| r.str_at("name").unwrap_or("a region").to_string()).collect()
}

/// `show-climate`: the profile as the engine uses it, where it comes from and the regions in it.
pub fn show(name: &str, editor: &Editor) -> R<Json> {
    let doc = &editor.document;
    let climates = resolved(doc)?;
    let c = climates.named(name).ok_or_else(|| format!("no climate called {name}"))?;
    let own = doc.get("climates").and_then(|l| l.as_array()).is_some_and(|l| l.iter().any(|j| j.str_at("name") == Some(name)));
    let source = match (own, library().iter().any(|l| l.name == name)) {
        (true, true) => "design, over the library's",
        (true, false) => "design",
        _ => "library",
    };
    let users = if name == TEMPERATE { temperate_users(doc) } else { users(name, doc) };
    Ok(Json::object(vec![
        ("source", Json::str(source)),
        ("regions", Json::array(users.into_iter().map(Json::str).collect())),
        ("profile", to_json(c)),
    ]))
}

fn temperate_users(doc: &Json) -> Vec<String> {
    let regions = doc.get("regions").and_then(|r| r.as_array()).cloned().unwrap_or_default();
    regions
        .iter()
        .filter(|r| r.str_at("climate").is_none_or(|c| c == TEMPERATE))
        .map(|r| r.str_at("name").unwrap_or("a region").to_string())
        .collect()
}

/// `list climates`: each climate the design can use, where it comes from and how many regions are in it.
pub fn list(editor: &Editor) -> R<Vec<Json>> {
    let doc = &editor.document;
    let climates = resolved(doc)?;
    Ok(climates
        .list
        .iter()
        .enumerate()
        .map(|(k, c)| {
            let users = if c.name == TEMPERATE { temperate_users(doc) } else { users(&c.name, doc) };
            Json::object(vec![
                ("index", Json::num(k as f64)),
                ("name", Json::str(&c.name)),
                ("label", Json::str(&c.label)),
                ("regions", Json::num(users.len() as f64)),
            ])
        })
        .collect())
}

/// The checkout's tree models, found up from the working folder.
pub fn trees_dir() -> Option<std::path::PathBuf> {
    let here = std::env::current_dir().ok()?;
    crate::assets::repository(&here).map(|r| r.join("world/assets/generated/trees"))
}

fn issue(error: bool, code: &str, subject: &str, message: String) -> Issue {
    Issue { error, code: code.into(), subject: subject.into(), message }
}

/// Regions in unknown climates, broken or temperate-overriding design climates, and species with no tree model.
pub fn issues(design: &world::AeoliaDesign, trees: Option<&std::path::Path>) -> Vec<Issue> {
    let mut out = vec![];
    let climates = Climates::of(design);
    for c in &design.climates {
        if c.is_temperate() {
            out.push(issue(true, "climate-temperate-fixed", &c.name, "temperate is today's look and can't be changed; make a climate of your own".into()));
        }
        for p in c.problems() {
            out.push(issue(true, "climate-invalid", &c.name, format!("{}: {p}", c.name)));
        }
    }
    for r in design.regions.iter().chain(std::iter::once(&design.default)) {
        if let Some(name) = r.climate.as_deref().filter(|n| climates.index(n).is_none()) {
            let subject = if r.name.is_empty() { "default" } else { &r.name };
            out.push(issue(true, "climate-unknown", subject, format!("{subject} is in climate {name}, which neither the library nor the design has")));
        }
    }
    if let Some(dir) = trees.filter(|d| d.is_dir()) {
        let used: Vec<&str> = design.regions.iter().filter_map(|r| r.climate.as_deref()).collect();
        for c in climates.list.iter().filter(|c| used.contains(&c.name.as_str())) {
            for kind in [0, 1, 2] {
                for model in c.species.of_kind(kind).unwrap_or_default() {
                    if !dir.join(format!("{model}.glb")).exists() {
                        out.push(issue(false, "climate-species-unknown", &c.name, format!("{}: no tree model {model} yet, so today's trees grow there", c.name)));
                    }
                }
            }
        }
    }
    out
}
