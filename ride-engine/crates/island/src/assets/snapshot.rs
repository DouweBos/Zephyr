//! Stills of the world's model files through the ride engine's renderer (`viewer::stage`): its shaders and light.
use super::{ANGLES, AssetTool, LEVEL_VIEWS, TIMES, WEATHERS};
use super::catalog::Asset;
use crate::edit::R;
use crate::json::Json;
use crate::tool::{Output, standardized, temporary_png};
use std::path::{Path, PathBuf};
use viewer::stage::{Piece, Still};

fn size(args: &Json) -> R<[i64; 2]> {
    let text = args.str_at("size").unwrap_or("960x640");
    let parts: Vec<i64> = text.split('x').filter(|s| !s.is_empty()).filter_map(|s| crate::edit::swift_int(s)).collect();
    if parts.len() != 2 || !(64..=4096).contains(&parts[0]) || !(64..=4096).contains(&parts[1]) {
        return Err("size is WIDTHxHEIGHT".into());
    }
    Ok([parts[0], parts[1]])
}

/// The hour each time of day is drawn at, as `viewer::light` names them.
fn light(time: &str) -> &'static str {
    match time {
        "morning" => "dawn",
        "evening" => "golden",
        "night" => "night",
        _ => "midday",
    }
}

/// The asset's pieces in a row: each level asked for (or the variant's file), dressed as the kind it stands in for.
fn pieces(asset: &Asset, levels: &str, variant: Option<&str>) -> R<Vec<Piece>> {
    let stem = asset.id.rsplit('/').next().unwrap_or(&asset.id);
    if asset.category == "trees" {
        let (kind, variant) = viewer::stage::tree(stem).ok_or_else(|| format!("{}: not a tree the world grows", asset.id))?;
        return Ok(vec![Piece::Tree { kind, variant }]);
    }
    if matches!(asset.category, "animals" | "spectators") {
        if let Some((kind, variant)) = viewer::stage::life(stem, variant) {
            return Ok(vec![Piece::Life { kind, variant }]);
        }
    }
    // Generated files stand in for nothing: painted as a house's parts by their material names.
    let (kind, number) = asset
        .replaces
        .as_ref()
        .and_then(|r| r.split_once('-'))
        .and_then(|(k, v)| Some((render::dressing::modelled::kind(k)?, v.parse().ok()?)))
        .unwrap_or((5, 0));
    let file = |path: &str| Piece::File { path: PathBuf::from(path), kind, variant: number };
    if let Some(path) = variant.and_then(|v| asset.variants.iter().find(|x| x.name == v)).and_then(|x| x.file.as_deref()) {
        return Ok(vec![file(path)]);
    }
    let chosen: Vec<Piece> =
        asset.levels.iter().filter(|l| levels == "all" || l.name == levels).filter_map(|l| l.file.as_deref()).map(file).collect();
    if chosen.is_empty() {
        let names: Vec<&str> = asset.levels.iter().map(|l| l.name.as_str()).collect();
        return Err(format!("{} has no {levels} level; it has {}", asset.id, names.join(", ")));
    }
    Ok(chosen)
}

impl AssetTool {
    /// An asset by its id, or by the `<kind>-<variant>` its sidecar says it stands in for (house-2).
    fn by_id_or_replaces(&mut self, args: &Json, key: &str) -> R<Asset> {
        if let Some(id) = args.str_at(key) {
            let catalog = self.catalog();
            if catalog.asset(id).is_none() {
                if let Some(a) = catalog.assets.iter().find(|a| a.replaces.as_deref() == Some(id)) {
                    return Ok(a.clone());
                }
            }
        }
        self.find(args, key).cloned()
    }

    pub(super) fn snapshot(&mut self, args: &Json) -> R<Output> {
        let assets_dir = self.repository.as_ref().map(|r| r.join("world/assets")).ok_or("no world/assets folder: run inside the repository")?;
        let asset = self.by_id_or_replaces(args, "id")?;
        let mut assets = vec![asset.clone()];
        if args.str_at("compare").is_some() {
            assets.push(self.by_id_or_replaces(args, "compare")?);
        }
        let variant = args.str_at("variant");
        if let Some(v) = variant {
            if !asset.variants.iter().any(|x| x.name == v) {
                let names: Vec<&str> = asset.variants.iter().map(|x| x.name.as_str()).collect();
                return Err(format!("{} has no variant {v}; it has {}", asset.id, names.join(", ")));
            }
        }
        let pick = |key: &str, allowed: &[&str], default: &str| -> R<String> {
            match args.str_at(key) {
                None => Ok(default.into()),
                Some(v) if allowed.contains(&v) => Ok(v.into()),
                Some(_) => Err(format!("{key} is one of {}", allowed.join(", "))),
            }
        };
        let angle = pick("angle", &ANGLES, "three-quarter")?;
        let levels = pick("levels", &LEVEL_VIEWS, "all")?;
        let time = pick("time", &TIMES, "midday")?;
        let weather = pick("weather", &WEATHERS, "clear")?;
        let backdrop = pick("backdrop", &["ground", "plain"], "ground")?;
        if args.get("wireframe").and_then(|w| w.as_bool()).unwrap_or(false) {
            return Err("the ride engine draws no wireframe: assets-show gives the triangle counts".into());
        }
        let size = size(args)?;
        let shot = standardized(Path::new(&args.str_at("out").map(String::from).unwrap_or_else(temporary_png))).to_string_lossy().into_owned();
        let mut row = Vec::new();
        for a in &assets {
            row.extend(pieces(a, &levels, variant.filter(|_| a.id == asset.id))?);
        }
        let atmosphere = viewer::light::with_weather(viewer::light::atmosphere(light(&time))?, &weather)?;
        let gpu = viewer::gpu::Gpu::new(false)?;
        let (w, h) = (size[0] as u32, size[1] as u32);
        // A tree's levels go by distance: each drawn from inside its own band, side by side for all.
        let trees = assets.iter().all(|a| a.category == "trees");
        let views: Vec<Option<&str>> = match (trees, levels.as_str()) {
            (false, _) => vec![None],
            (true, "all") => vec![Some("near"), Some("mid"), Some("far")],
            (true, l) => vec![Some(l)],
        };
        let panel = (w / views.len() as u32).max(64);
        let mut image = image::RgbaImage::new(panel * views.len() as u32, h);
        for (k, level) in views.iter().enumerate() {
            let still = Still {
                pieces: row.iter().map(Piece::copy).collect(),
                angle: angle.clone(),
                atmosphere: atmosphere.clone(),
                ground: backdrop == "ground",
                size: (panel, h),
                level: level.map(String::from),
            };
            let one = viewer::stage::render(&gpu, &assets_dir, &still)?;
            image::imageops::replace(&mut image, &one, (k as u32 * panel) as i64, 0);
        }
        image.save(&shot).map_err(|e| format!("{shot}: {e}"))?;
        let png = std::fs::read(&shot).map_err(|e| format!("{shot}: {e}"))?;
        Ok(Output {
            json: Json::object(vec![
                ("ok", Json::bool(true)),
                ("out", Json::str(&shot)),
                ("assets", Json::array(assets.iter().map(|a| Json::str(&a.id)).collect())),
                ("width", Json::num(size[0] as f64)),
                ("height", Json::num(size[1] as f64)),
            ]),
            png: Some(png),
            is_error: false,
        })
    }
}
