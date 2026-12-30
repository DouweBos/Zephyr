//! The Models view's catalogue: the app's code-built scenery models (the `meshes` crate's model sets) and every model
//! file the asset commands list, with their counts and the asset check's findings.
use crate::assets::catalog::{Asset, Catalog};
use crate::assets::checks::{budget, check};
use meshes::models::model_sets;
use meshes::scenery::{SceneryKind, SceneryMeshes};
use serde_json::{Value, json};
use std::path::Path;

/// `LampPost` as `lamp-post`, the asset commands' spelling of code models.
pub fn kebab(kind: SceneryKind) -> String {
    let mut out = String::new();
    for (i, c) in format!("{kind:?}").chars().enumerate() {
        if c.is_uppercase() && i > 0 {
            out.push('-');
        }
        out.push(c.to_ascii_lowercase());
    }
    out
}

/// Which shelf of the catalogue a code model sits on.
fn code_category(kind: SceneryKind) -> &'static str {
    use SceneryKind as K;
    match kind {
        K::Broadleaf | K::Shrub | K::Conifer | K::Poplar => "trees",
        K::Rock | K::Tussock | K::Pool | K::VineBlock | K::Serac | K::SnowBank => "nature",
        K::House | K::FarHouse | K::ClimbHouse | K::FarClimbHouse | K::Windmill | K::Lighthouse | K::Belfry | K::Chapel
        | K::Beacon | K::Fort | K::Refuge | K::MarketHall | K::SummitTower => "buildings",
        K::Cow | K::Sheep | K::Horse => "animals",
        K::Fan => "spectators",
        _ => "props",
    }
}

/// The far stand-in the world swaps a code model for in the distance.
pub fn far_partner(kind: SceneryKind) -> Option<SceneryKind> {
    match kind {
        SceneryKind::House => Some(SceneryKind::FarHouse),
        SceneryKind::ClimbHouse => Some(SceneryKind::FarClimbHouse),
        _ => None,
    }
}

pub fn counts(m: &SceneryMeshes) -> (usize, usize) {
    m.parts().fold((0, 0), |(t, v), (_, mesh)| (t + mesh.indices.len() / 3, v + mesh.positions.len()))
}

/// A code model's kind and variants by its `code/<kind>` id.
pub fn code_model(id: &str) -> Option<(SceneryKind, Vec<&'static SceneryMeshes>)> {
    let name = id.strip_prefix("code/")?;
    model_sets().into_iter().find(|(k, _)| kebab(*k) == name)
}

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

/// Every model, code-built first, each with what the list needs.
pub fn list(world: &Path) -> Value {
    let mut out = Vec::new();
    for (kind, variants) in model_sets() {
        if matches!(kind, SceneryKind::FarHouse | SceneryKind::FarClimbHouse) {
            continue;
        }
        // Modelled variants are empty here (drawn from their glb), so count the first built one.
        let (triangles, vertices) = variants.iter().map(|m| counts(m)).find(|c| c.0 > 0).unwrap_or_default();
        out.push(json!({
            "id": format!("code/{}", kebab(kind)), "name": kebab(kind), "source": "code", "category": code_category(kind),
            "triangles": triangles, "vertices": vertices, "variants": variants.len(),
            "levels": if far_partner(kind).is_some() { 2 } else { 1 }, "verdict": "code",
        }));
    }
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
    if let Some((kind, variants)) = code_model(id) {
        let level = |m: &SceneryMeshes, name: String| {
            let (t, v) = counts(m);
            json!({ "name": name, "triangles": t, "vertices": v })
        };
        let mut levels: Vec<Value> = variants.iter().enumerate().map(|(k, m)| level(m, format!("variant {k}"))).collect();
        if let Some((far, fars)) = far_partner(kind).and_then(|f| model_sets().into_iter().find(|(k, _)| *k == f)) {
            levels.extend(fars.iter().enumerate().map(|(k, m)| level(m, format!("{} {k}", kebab(far)))));
        }
        return Ok(json!({
            "id": id, "name": kebab(kind), "source": "code", "category": code_category(kind), "levels": levels,
            "variants": (0..variants.len()).map(|k| k.to_string()).collect::<Vec<_>>(),
            "note": "built in code by the meshes crate (app Ride/World), as the world places it",
        }));
    }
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
