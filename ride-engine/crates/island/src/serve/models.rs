//! The Models view's catalogue: every model file the asset commands list (the world draws no model built in code), with
//! their counts and the asset check's findings.
use crate::assets::catalog::{Asset, Catalog};
use crate::assets::checks::{budget, check};
use serde_json::{Value, json};
use std::path::Path;

fn verdict(findings: &[crate::assets::checks::Finding]) -> &'static str {
    if findings.iter().any(|f| f.error) {
        "error"
    } else if findings.is_empty() {
        "ok"
    } else {
        "warning"
    }
}

fn source(asset: &Asset) -> &'static str {
    let generated = asset.levels.iter().any(|l| l.file.as_deref().is_some_and(|f| f.contains("/generated/")));
    if generated { "generated" } else { "modelled" }
}

fn findings_json(findings: &[crate::assets::checks::Finding]) -> Value {
    Value::Array(
        findings
            .iter()
            .map(|f| json!({ "severity": if f.error { "error" } else { "warning" }, "code": f.code, "message": f.message }))
            .collect(),
    )
}

/// Every model file, each with what the list needs.
pub fn list(world: &Path) -> Value {
    let mut out = Vec::new();
    let catalog = Catalog::new(world);
    for asset in &catalog.assets {
        let findings = check(asset);
        let near = asset.levels.first();
        out.push(json!({
            "id": asset.id, "name": asset.name, "source": source(asset), "category": asset.category,
            "triangles": near.map_or(0, |l| l.triangles), "vertices": near.map_or(0, |l| l.vertices),
            "variants": asset.variants.len(), "levels": asset.levels.len(), "verdict": verdict(&findings),
            "findings": findings.len(),
        }));
    }
    json!({ "models": out, "unreadable": catalog.unreadable })
}

/// One model in full: its levels or variants with counts and sizes, its budget and findings.
pub fn info(world: &Path, id: &str) -> Result<Value, String> {
    let catalog = Catalog::new(world);
    let asset = catalog.asset(id).ok_or_else(|| format!("no model {id}"))?;
    let findings = check(asset);
    let b = budget(asset.category);
    Ok(json!({
        "id": asset.id, "name": asset.name, "source": source(asset), "category": asset.category,
        "levels": asset.levels.iter().map(|l| json!({
            "name": l.name, "triangles": l.triangles, "vertices": l.vertices, "size": l.size(),
            "file": l.file.as_deref().map(|f| Path::new(f).file_name().map(|n| n.to_string_lossy().into_owned())),
            "textures": l.textures.iter().map(|t| json!({ "name": t.name, "width": t.width, "height": t.height })).collect::<Vec<_>>(),
        })).collect::<Vec<_>>(),
        "variants": asset.variants.iter().map(|v| v.name.clone()).collect::<Vec<_>>(),
        "animations": asset.animations, "replaces": asset.replaces, "afloat": asset.afloat,
        "budget": { "triangles": b.triangles, "vertices": b.vertices, "texture": b.texture },
        "verdict": verdict(&findings), "findings": findings_json(&findings),
    }))
}

/// The models the World view can place: each model file standing in for a kind and variant (`house-2`), and the
/// world's own trees, plants and animals the dressing draws.
pub fn placeable(world: &Path) -> Value {
    let mut out: Vec<Value> = Catalog::new(world)
        .assets
        .iter()
        .filter_map(|a| {
            let model = a.replaces.as_ref()?;
            crate::instances::model(model).ok()?;
            Some(json!({ "model": model, "name": a.name, "category": a.category, "asset": a.id }))
        })
        .collect();
    // A broadleaf or conifer the habitat picks, then each tree species pinned (`trees::PINNED`).
    let mut own: Vec<(String, String, &str)> = [("broadleaf-1", "Broadleaf (by habitat)"), ("conifer-1", "Conifer (by habitat)")]
        .map(|(m, n)| (m.to_string(), n.to_string(), "trees"))
        .to_vec();
    for s in render::dressing::trees::SPECIES.iter().filter(|s| s.kind != meshes::scenery::SceneryKind::Shrub as u8) {
        let (kind, model) = render::dressing::trees::by_file(s.file).expect("a species names its file");
        let (stem, n) = s.file.rsplit_once('_').unwrap_or((s.file, "0"));
        let mut name = stem[..1].to_uppercase() + &stem[1..];
        if n != "0" {
            name += &format!(" {}", n.parse::<u8>().unwrap_or(0) + 1);
        }
        own.push((format!("{}-{}", meshes::scenery::KIND_NAMES[kind as usize], render::dressing::trees::PINNED + model), name, "trees"));
    }
    for (model, name, category) in [
        ("shrub-0", "Shrub", "nature"), ("shrub-1", "Shrub 2", "nature"), ("shrub-2", "Shrub 3", "nature"), ("rock-0", "Rock", "nature"),
        ("rock-1", "Rock 2", "nature"), ("rock-2", "Rock 3", "nature"), ("cow-0", "Cow", "animals"), ("sheep-0", "Sheep", "animals"),
        ("horse-0", "Horse", "animals"),
    ] {
        own.push((model.to_string(), name.to_string(), category));
    }
    for (model, name, category) in own {
        if !out.iter().any(|m| m["model"] == model.as_str()) {
            out.push(json!({ "model": model, "name": name, "category": category }));
        }
    }
    out.sort_by(|a, b| (a["category"].as_str(), a["name"].as_str()).cmp(&(b["category"].as_str(), b["name"].as_str())));
    Value::Array(out)
}
