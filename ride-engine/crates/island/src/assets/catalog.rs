//! Every model file the asset commands list: the generated ones (world/assets/generated/) and modelled ones
//! (world/assets/models/<category>/<id>.glb, with `_mid`/`_far` levels, `_<variant>` files and a `<id>.json` sidecar).
use super::glb::{Glb, Texture};
use std::collections::BTreeMap;
use std::path::Path;

pub const CATEGORIES: [&str; 8] = ["bikes", "riders", "spectators", "animals", "buildings", "trees", "nature", "props"];
const LEVEL_SUFFIXES: [&str; 2] = ["mid", "far"];
const ANIMATED_GESTURES: [&str; 4] = ["clap", "wave", "cheer", "flag"];
/// Riders take the app's kit colours (Theme.World.kits, in order).
const RIDER_KITS: [&str; 6] = ["salmon", "lilac", "mint", "sky", "sand", "navy"];

#[derive(Clone, Debug)]
pub struct Level {
    pub name: String,
    pub file: Option<String>,
    pub triangles: i64,
    pub vertices: i64,
    pub min: [f64; 3],
    pub max: [f64; 3],
    pub textures: Vec<Texture>,
}

impl Level {
    pub fn size(&self) -> [f64; 3] {
        [self.max[0] - self.min[0], self.max[1] - self.min[1], self.max[2] - self.min[2]]
    }
}

#[derive(Clone, Debug)]
pub struct Variant {
    pub name: String,
    pub file: Option<String>,
}

#[derive(Clone, Debug)]
pub struct Asset {
    pub id: String,
    pub name: String,
    pub category: &'static str,
    pub levels: Vec<Level>,
    pub variants: Vec<Variant>,
    pub animations: Vec<String>,
    pub replaces: Option<String>,
    pub afloat: bool,
    /// How far its foundations reach below ground by design (its sidecar's), metres.
    pub foundation: f64,
    /// Where its origin is when that isn't its foot (its sidecar's): `hub` for sails turned about it, `free` for
    /// glyphs placed on a sign's face, `body` for a bird in flight, `stride` for a runner leaning ahead of its foot.
    pub pivot: Option<String>,
    /// Drawn only up close (a runner beside the rider), so it needs no far level.
    pub near_only: bool,
}

/// What a generated model's name says of it, where it has no sidecar: hulls and water birds sit in the water, a bird in
/// flight hangs about its body, and the runner is drawn only beside the rider, mid-stride ahead of its foot.
fn generated_traits(stem: &str) -> (bool, Option<String>, bool) {
    let afloat = ["boat", "yacht", "ferry", "swan", "duck"].iter().any(|b| stem.contains(b));
    let pivot = match stem {
        "bird" => Some("body".to_string()),
        "person_runner" => Some("stride".to_string()),
        _ => None,
    };
    (afloat, pivot, stem == "person_runner")
}

#[derive(Default)]
pub struct Catalog {
    pub assets: Vec<Asset>,
    /// Files that couldn't be read, with why.
    pub unreadable: BTreeMap<String, String>,
}

fn category_of_generated(folder: &str, file: &str) -> Option<&'static str> {
    match folder {
        "bike" => Some("bikes"),
        "rider" => Some("riders"),
        "trees" => Some("trees"),
        "life" if file.starts_with("person") => Some("spectators"),
        "life" if ["cow", "sheep", "horse"].iter().any(|a| file.starts_with(a)) => Some("animals"),
        "life" => Some("props"),
        _ => None,
    }
}

fn folders(dir: &Path) -> Vec<String> {
    let mut out: Vec<String> = std::fs::read_dir(dir)
        .into_iter()
        .flatten()
        .flatten()
        .filter(|e| e.path().is_dir())
        .map(|e| e.file_name().to_string_lossy().into_owned())
        .collect();
    out.sort();
    out
}

#[derive(Default)]
struct Sidecar {
    name: Option<String>,
    replaces: Option<String>,
    afloat: Option<bool>,
    foundation: Option<f64>,
    pivot: Option<String>,
    levels: BTreeMap<String, String>,
    variants: BTreeMap<String, String>,
}

fn sidecar(path: &Path) -> Option<Sidecar> {
    let v: serde_json::Value = serde_json::from_slice(&std::fs::read(path).ok()?).ok()?;
    let s = |k: &str| v.get(k).and_then(|x| x.as_str()).map(String::from);
    let map = |k: &str| -> BTreeMap<String, String> {
        v.get(k)
            .and_then(|m| m.as_object())
            .map(|m| m.iter().filter_map(|(a, b)| b.as_str().map(|b| (a.clone(), b.to_string()))).collect())
            .unwrap_or_default()
    };
    Some(Sidecar {
        name: s("name"),
        replaces: s("replaces"),
        afloat: v.get("afloat").and_then(|b| b.as_bool()),
        foundation: v.get("foundation").and_then(|f| f.as_f64()),
        pivot: s("pivot"),
        levels: map("levels"),
        variants: map("variants"),
    })
}

impl Catalog {
    pub fn new(world: &Path) -> Catalog {
        let mut c = Catalog::default();
        let generated = world.join("assets/generated");
        for folder in folders(&generated) {
            let f = folder.clone();
            c.scan(&generated.join(&folder), &move |file| category_of_generated(&f, file));
        }
        let modelled = world.join("assets/models");
        for folder in folders(&modelled) {
            let Some(cat) = CATEGORIES.iter().find(|c| **c == folder).copied() else { continue };
            c.scan(&modelled.join(&folder), &move |_| Some(cat));
        }
        c
    }

    pub fn asset(&self, id: &str) -> Option<&Asset> {
        self.assets.iter().find(|a| a.id == id)
    }

    /// Assets matching `search` (in id or name) in `category`.
    pub fn filtered(&self, category: Option<&str>, search: &str) -> Vec<&Asset> {
        let needle = search.to_lowercase();
        self.assets
            .iter()
            .filter(|a| {
                category.is_none_or(|c| a.category == c)
                    && (needle.is_empty() || a.id.to_lowercase().contains(&needle) || a.name.to_lowercase().contains(&needle))
            })
            .collect()
    }

    fn scan(&mut self, folder: &Path, category: &dyn Fn(&str) -> Option<&'static str>) {
        let mut stems: Vec<String> = std::fs::read_dir(folder)
            .into_iter()
            .flatten()
            .flatten()
            .map(|e| e.file_name().to_string_lossy().into_owned())
            .filter(|n| n.ends_with(".glb"))
            .map(|n| n[..n.len() - 4].to_string())
            .collect();
        stems.sort();
        stems.dedup();
        // A file is a level or variant of another when that one's stem plus `_<word>` names it.
        let base = |stem: &str| -> Option<(String, String)> {
            let cut = stem.rfind('_')?;
            let (head, word) = (&stem[..cut], &stem[cut + 1..]);
            stems.iter().any(|s| s == head).then(|| (head.to_string(), word.to_string()))
        };
        let path = |f: &str| folder.join(f).to_string_lossy().into_owned();
        for stem in stems.iter().filter(|s| base(s).is_none()) {
            let Some(category) = category(stem) else { continue };
            let side = sidecar(&folder.join(format!("{stem}.json")));
            let mut level_files = vec![("near".to_string(), format!("{stem}.glb"))];
            let mut variants: Vec<Variant> = vec![];
            for other in &stems {
                let Some((head, word)) = base(other) else { continue };
                if &head != stem {
                    continue;
                }
                if LEVEL_SUFFIXES.contains(&word.as_str()) {
                    level_files.push((word, format!("{other}.glb")));
                } else {
                    variants.push(Variant { name: word, file: Some(path(&format!("{other}.glb"))) });
                }
            }
            // Nearest first, as the levels draw: sorted stems put `_far` before `_mid`.
            level_files.sort_by_key(|(n, _)| if n == "near" { 0 } else { 1 + LEVEL_SUFFIXES.iter().position(|w| w == n).unwrap_or(9) });
            if let Some(s) = &side {
                for (name, file) in &s.levels {
                    if !level_files.iter().any(|(n, _)| n == name) {
                        level_files.push((name.clone(), file.clone()));
                    }
                }
                for (name, file) in &s.variants {
                    variants.push(Variant { name: name.clone(), file: Some(path(file)) });
                }
            }
            let (mut levels, mut animations) = (vec![], vec![]);
            for (name, file) in &level_files {
                let url = folder.join(file);
                match Glb::read(&url) {
                    Ok(glb) => {
                        let finite = glb.min[0].is_finite();
                        levels.push(Level {
                            name: name.clone(),
                            file: Some(url.to_string_lossy().into_owned()),
                            triangles: glb.triangles,
                            vertices: glb.vertices,
                            min: if finite { glb.min } else { [0.0; 3] },
                            max: if glb.max[0].is_finite() { glb.max } else { [0.0; 3] },
                            textures: glb.textures,
                        });
                        if name == "near" {
                            animations = glb.animations;
                        }
                    }
                    Err(e) => {
                        self.unreadable.insert(format!("{category}/{stem}"), format!("{file}: {e}"));
                    }
                }
            }
            if levels.is_empty() {
                continue;
            }
            if category == "riders" {
                variants.extend(RIDER_KITS.iter().map(|k| Variant { name: format!("kit-{k}"), file: None }));
            }
            // Standing spectators clap, wave, cheer or hold a flag in the life shader; other gestures are files.
            if category == "spectators" && stem.chars().last().is_some_and(|c| c.is_numeric()) {
                let mut v: Vec<Variant> = ANIMATED_GESTURES.iter().map(|g| Variant { name: g.to_string(), file: None }).collect();
                v.extend(variants);
                variants = v;
            }
            let (named_afloat, named_pivot, near_only) = generated_traits(stem);
            let afloat = side.as_ref().and_then(|s| s.afloat).unwrap_or(named_afloat);
            let foundation = side.as_ref().and_then(|s| s.foundation).unwrap_or(0.0);
            let pivot = side.as_ref().and_then(|s| s.pivot.clone()).or(named_pivot);
            self.assets.push(Asset {
                id: format!("{category}/{stem}"),
                name: side.as_ref().and_then(|s| s.name.clone()).unwrap_or(stem.clone()),
                category,
                levels,
                variants,
                animations,
                replaces: side.and_then(|s| s.replaces),
                afloat,
                foundation,
                pivot,
                near_only,
            });
        }
    }
}
