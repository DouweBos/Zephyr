//! The asset commands (`assets-list`, `-show`, `-check`, `-snapshot`): the world's model files with their checks,
//! and stills from Zephyr World of those and of the app's code models (by `<kind>-<variant>`).
pub mod catalog;
pub mod checks;
pub mod glb;
mod snapshot;

use crate::edit::R;
use crate::json::Json;
use crate::tool::{Output, standardized};
use catalog::{Asset, Catalog};
pub use catalog::CATEGORIES;
use checks::Finding;
use std::path::{Path, PathBuf};

pub const ANGLES: [&str; 5] = ["front", "three-quarter", "side", "back", "top"];
pub const TIMES: [&str; 4] = ["morning", "midday", "evening", "night"];
pub const WEATHERS: [&str; 4] = ["clear", "overcast", "rain", "fog"];
pub const LEVEL_VIEWS: [&str; 4] = ["all", "near", "mid", "far"];
/// The models message `cargo run -p meshes --example models` writes, which Zephyr World's gallery renders the code models from.
pub const MODELS_PATH: &str = "app/Zephyr/build/snapshots/models/models.zwl.gz";

/// The checkout holding `start`, found upward by its `world/project.godot`.
pub fn repository(start: &Path) -> Option<PathBuf> {
    let mut folder = standardized(start);
    loop {
        if folder.join("world/project.godot").exists() {
            return Some(folder);
        }
        if !folder.pop() {
            return None;
        }
    }
}

pub struct AssetTool {
    pub repository: Option<PathBuf>,
    cached: Option<Catalog>,
}

fn r2(v: f64) -> f64 {
    (v * 100.0).round() / 100.0
}

impl AssetTool {
    pub fn new(repository: Option<PathBuf>) -> Self {
        AssetTool { repository, cached: None }
    }

    fn catalog(&mut self) -> &Catalog {
        if self.cached.is_none() {
            self.cached = Some(self.repository.as_ref().map(|r| Catalog::new(&r.join("world"))).unwrap_or_default());
        }
        self.cached.as_ref().unwrap()
    }

    pub fn run(&mut self, name: &str, args: &Json) -> R<Output> {
        match name {
            "assets-list" => {
                let category = match args.str_at("category") {
                    Some(c) => Some(CATEGORIES.iter().find(|x| **x == c).copied().ok_or_else(|| format!("no category {c}"))?),
                    None => None,
                };
                let search = args.str_at("search").unwrap_or("").to_string();
                let assets: Vec<Json> = self.catalog().filtered(category, &search).into_iter().map(summary).collect();
                Ok(Output::new(Json::object(vec![
                    ("count", Json::num(assets.len() as f64)),
                    ("assets", Json::array(assets)),
                    ("codeModels", Json::str(format!("the app's code models render by <kind>-<variant> (house-2) from {MODELS_PATH}"))),
                ])))
            }
            "assets-show" => {
                let asset = self.find(args, "id")?.clone();
                Ok(Output::new(detail(&asset)))
            }
            "assets-check" => {
                let findings = if args.str_at("id").is_some() {
                    checks::check(&self.find(args, "id")?.clone())
                } else {
                    checks::check_all(self.catalog())
                };
                let errors = findings.iter().filter(|f| f.error).count();
                Ok(Output::new(Json::object(vec![
                    ("ok", Json::bool(errors == 0)),
                    ("errors", Json::num(errors as f64)),
                    ("warnings", Json::num((findings.len() - errors) as f64)),
                    ("findings", Json::array(findings.iter().map(finding).collect())),
                ])))
            }
            "assets-snapshot" => self.snapshot(args),
            _ => Err(format!("no asset command {name}")),
        }
    }

    fn find(&mut self, args: &Json, key: &str) -> R<&Asset> {
        let id = args.str_at(key).ok_or_else(|| format!("{key} is required"))?.to_string();
        let catalog = self.catalog();
        if let Some(a) = catalog.asset(&id) {
            return Ok(a);
        }
        let needle = id.to_lowercase();
        let near: Vec<&str> = catalog.assets.iter().map(|a| a.id.as_str()).filter(|a| a.to_lowercase().contains(&needle)).take(5).collect();
        Err(format!("no asset {id}{}", if near.is_empty() { String::new() } else { format!("; did you mean {}?", near.join(", ")) }))
    }
}

fn summary(a: &Asset) -> Json {
    let mut json = Json::object(vec![
        ("id", Json::str(&a.id)),
        ("category", Json::str(a.category)),
        ("levels", Json::array(a.levels.iter().map(|l| Json::str(format!("{} {}t {}v", l.name, l.triangles, l.vertices))).collect())),
    ]);
    if !a.variants.is_empty() {
        json.put("variants", Json::array(a.variants.iter().map(|v| Json::str(&v.name)).collect()));
    }
    if let Some(r) = &a.replaces {
        json.put("replaces", Json::str(r));
    }
    json
}

fn detail(a: &Asset) -> Json {
    let levels: Vec<Json> = a
        .levels
        .iter()
        .map(|l| {
            let size = l.size();
            let mut json = Json::object(vec![
                ("name", Json::str(&l.name)),
                ("triangles", Json::num(l.triangles as f64)),
                ("vertices", Json::num(l.vertices as f64)),
                ("size", Json::numbers(&size.map(r2))),
                ("min", Json::numbers(&l.min.map(r2))),
            ]);
            if let Some(f) = &l.file {
                json.put("file", Json::str(f));
            }
            if !l.textures.is_empty() {
                json.put(
                    "textures",
                    Json::array(l.textures.iter().map(|t| Json::str(format!("{} {}x{}", t.name, t.width, t.height))).collect()),
                );
            }
            json
        })
        .collect();
    let mut json = summary(a);
    json.put("name", Json::str(&a.name));
    json.put("levels", Json::array(levels));
    if !a.animations.is_empty() {
        json.put("animations", Json::array(a.animations.iter().map(Json::str).collect()));
    }
    let b = checks::budget(a.category);
    json.put(
        "budget",
        Json::object(vec![
            ("triangles", Json::num(b.triangles as f64)),
            ("vertices", Json::num(b.vertices as f64)),
            ("texture", Json::num(b.texture as f64)),
            ("height", Json::numbers(&[b.height.0, b.height.1])),
        ]),
    );
    json.put("findings", Json::array(checks::check(a).iter().map(finding).collect()));
    json
}

fn finding(f: &Finding) -> Json {
    Json::object(vec![
        ("severity", Json::str(if f.error { "error" } else { "warning" })),
        ("code", Json::str(&f.code)),
        ("asset", Json::str(&f.asset)),
        ("message", Json::str(&f.message)),
    ])
}
