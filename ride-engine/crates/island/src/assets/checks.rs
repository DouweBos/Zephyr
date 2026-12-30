//! Vets an asset before the world uses it: triangles and vertices per level against its category's budget, texture
//! sizes, missing levels of detail, its size in metres, and its pivot standing on the ground at its middle.
use super::catalog::{Asset, Catalog, Level};

pub struct Budget {
    pub triangles: i64,
    pub vertices: i64,
    pub texture: i64,
    pub height: (f64, f64),
    pub needs_far: bool,
    pub sink: f64,
}

const MID_SHARE: f64 = 0.5;
const FAR_SHARE: f64 = 0.15;
const GROUND_TOLERANCE: f64 = 0.03;
const CENTRE_TOLERANCE: f64 = 0.25;

/// The heaviest shipped model in each category with about a quarter's headroom (convention, unreviewed).
pub fn budget(category: &str) -> Budget {
    let b = |triangles, vertices, texture, height, needs_far, sink| Budget { triangles, vertices, texture, height, needs_far, sink };
    match category {
        "bikes" => b(120_000, 60_000, 2048, (0.01, 1.3), false, 0.0),
        "riders" => b(125_000, 65_000, 4096, (1.0, 2.1), false, 0.0),
        "spectators" => b(8_000, 5_000, 2048, (0.9, 2.6), true, 0.0),
        "animals" => b(2_000, 2_000, 2048, (0.4, 2.2), false, 0.0),
        "buildings" => b(6_000, 12_000, 2048, (2.0, 60.0), true, 0.5),
        "trees" => b(8_000, 11_000, 2048, (0.3, 40.0), true, 1.0),
        "nature" => b(4_000, 8_000, 2048, (0.05, 40.0), false, 1.0),
        _ => b(4_000, 8_000, 2048, (0.02, 60.0), false, 0.0),
    }
}

#[derive(Clone, Debug)]
pub struct Finding {
    pub error: bool,
    pub code: String,
    pub asset: String,
    pub message: String,
}

fn format(v: f64) -> String {
    if v.abs() < 10.0 { format!("{v:.2}") } else { format!("{v:.1}") }
}

pub fn check(asset: &Asset) -> Vec<Finding> {
    let mut out = vec![];
    let mut add = |error: bool, code: &str, message: String| {
        out.push(Finding { error, code: code.into(), asset: asset.id.clone(), message })
    };
    let budget = budget(asset.category);
    for level in &asset.levels {
        let share = if level.name == "far" { FAR_SHARE } else if level.name == "mid" { MID_SHARE } else { 1.0 };
        let tris = (budget.triangles as f64 * share) as i64;
        let verts = (budget.vertices as f64 * share) as i64;
        if level.triangles > tris {
            add(true, "over-triangles", format!("{}: {} triangles, budget {tris}", level.name, level.triangles));
        }
        if level.vertices > verts {
            add(true, "over-vertices", format!("{}: {} vertices, budget {verts}", level.name, level.vertices));
        }
        for t in &level.textures {
            if t.width == 0 {
                add(false, "texture-unreadable", format!("{}: {}'s size couldn't be read", level.name, t.name));
            }
            if t.width.max(t.height) > budget.texture {
                add(true, "texture-too-large", format!("{}: {} is {}×{}, budget {}", level.name, t.name, t.width, t.height, budget.texture));
            }
            if t.width > 0 && (t.width & (t.width - 1) != 0 || t.height & (t.height - 1) != 0) {
                add(false, "texture-not-power-of-two", format!("{}: {} is {}×{}", level.name, t.name, t.width, t.height));
            }
        }
    }
    if budget.needs_far && !asset.near_only && !asset.levels.iter().any(|l| l.name == "far" || l.name == "mid") {
        add(false, "missing-lod", format!("{} are drawn far off: add a mid or far level", asset.category));
    }
    if let Some(near) = asset.levels.first() {
        out.extend(placement(asset, near, &budget));
    }
    out
}

fn placement(asset: &Asset, near: &Level, budget: &Budget) -> Vec<Finding> {
    let mut out = vec![];
    let mut add = |error: bool, code: &str, message: String| {
        out.push(Finding { error, code: code.into(), asset: asset.id.clone(), message })
    };
    let size = near.size();
    if size[1] <= 0.0 {
        return out;
    }
    if !(budget.height.0..=budget.height.1).contains(&size[1]) {
        let range = format!("{}–{} m", format(budget.height.0), format(budget.height.1));
        add(true, "scale", format!("it stands {} m tall; {} stand {range} (modelled in metres?)", format(size[1]), asset.category));
    }
    // Riders and bike parts are posed in the bike's own space, and a model with its own pivot (sails on their hub,
    // a sign's glyphs) stands where its placement puts that.
    if asset.category == "riders" || asset.category == "bikes" || asset.pivot.is_some() {
        return out;
    }
    let tolerance = 0.05f64.max(size[1] * GROUND_TOLERANCE);
    if !asset.afloat && (near.min[1] > tolerance || near.min[1] < -(tolerance + budget.sink.max(asset.foundation))) {
        add(true, "pivot-off-ground", format!("its base is {} m from its pivot; models stand on y = 0", format(near.min[1])));
    }
    let centre = ((near.min[0] + near.max[0]) / 2.0, (near.min[2] + near.max[2]) / 2.0);
    let footprint = size[0].max(size[2]);
    if footprint > 0.0 && (centre.0 * centre.0 + centre.1 * centre.1).sqrt() > footprint * CENTRE_TOLERANCE {
        add(false, "pivot-off-centre", format!("its middle is {}, {} m from its pivot", format(centre.0), format(centre.1)));
    }
    out
}

/// Every asset's findings, with the files that couldn't be read.
pub fn check_all(catalog: &Catalog) -> Vec<Finding> {
    let mut out: Vec<Finding> = catalog
        .unreadable
        .iter()
        .map(|(k, v)| Finding { error: true, code: "unreadable".into(), asset: k.clone(), message: v.clone() })
        .collect();
    out.extend(catalog.assets.iter().flat_map(check));
    out
}
