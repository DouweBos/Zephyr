//! `zephyr-island world-routes [--out <file>] [--check]`: Aeolia's routes, climbs and segments as the backend serves
//! them (`engine/catalog/world.json`, `/api/world/routes`), built from the baked level's route library so the plan
//! side, the web's route list and the ride all read the same routes.
use meshes::World;
use serde_json::{json, Value};
use std::path::{Path, PathBuf};
use world::route_library;

/// Heights along each route's profile, as a route card draws it.
const PROFILE_POINTS: usize = 48;
/// Lap times are worked out on the grade over the next 100 m every 100 m, as `RidePhysics::estimated_seconds` reads it.
const GRADE_STEP_M: f64 = 100.0;

/// The file in the repository holding the design.
pub fn default_out(design: &Path) -> Option<PathBuf> {
    crate::assets::repository(design).map(|r| r.join("engine/catalog/world.json"))
}

/// world.json from the design and the baked level at `level`.
pub fn build(design: &Path, level: &Path) -> Result<String, String> {
    let text = std::fs::read_to_string(design).map_err(|e| format!("{}: {e}", design.display()))?;
    let world = World::from_design(&text, &crate::bake::climbs(design))?.with_level(meshes::baked::Baked::open(level)?);
    Ok(facts(&world))
}

fn facts(w: &World) -> String {
    let routes: Vec<Value> = w
        .route_entries()
        .iter()
        .filter_map(|e| route_library::from_entry(&w.map, e))
        .map(|r| {
            let summit = r.summit_m();
            let length = r.length_m();
            let grades: Vec<f64> = (0..).map(|k| k as f64 * GRADE_STEP_M).take_while(|d| *d < length).map(|d| r.smoothed_grade(d, GRADE_STEP_M)).collect();
            let step = length / PROFILE_POINTS as f64;
            let profile: Vec<f64> = (0..=PROFILE_POINTS).map(|k| (r.profile_elevation(k as f64 * step) * 10.0).round() / 10.0).collect();
            let mut route = json!({
                "id": r.id,
                "name": r.name,
                "style": r.style.name(),
                "isLoop": r.is_loop,
                "isClassicClimb": r.style.name() == "classic",
                "lengthM": length,
                "gainM": r.gain_m().round(),
                "profile": profile,
                "grades": grades,
                "segments": r.segments.iter().map(|s| json!({
                    "id": s.segment.id, "name": s.segment.name, "kind": s.segment.kind, "startM": s.start_m, "endM": s.end_m,
                })).collect::<Vec<_>>(),
            });
            // Absent rather than null without a KOM, as the plan side reads an optional.
            if let Some(m) = summit {
                route["summitM"] = json!(m);
            }
            route
        })
        .collect();
    let climbs: Vec<Value> = world::hub::listed(&w.map.islands).iter().map(|c| serde_json::to_value(c).unwrap_or_default()).collect();
    let segments: Vec<&str> = w.map.segments.iter().map(|s| s.id.as_str()).collect();
    let lines: Vec<String> = routes.iter().map(|r| format!("    {r}")).collect();
    format!(
        "{{\n  \"climbs\": {},\n  \"segmentIDs\": {},\n  \"routes\": [\n{}\n  ]\n}}\n",
        Value::Array(climbs),
        json!(segments),
        lines.join(",\n")
    )
}

pub fn main(design: &Path, out: Option<&str>, check: bool) -> i32 {
    let Some(out) = out.map(PathBuf::from).or_else(|| default_out(design)) else {
        eprintln!("zephyr-island: no --out and no repository round the design");
        return 2;
    };
    let Some(level) = crate::bake::default_out(design) else {
        eprintln!("zephyr-island: no baked level round the design");
        return 2;
    };
    let built = match build(design, &level) {
        Ok(b) => b,
        Err(e) => {
            eprintln!("zephyr-island: couldn't build the world: {e}");
            return 1;
        }
    };
    if check {
        if std::fs::read_to_string(&out).unwrap_or_default() == built {
            return 0;
        }
        eprintln!("{} is behind the level: run scripts/bake-level.sh", out.display());
        return 3;
    }
    match std::fs::write(&out, built) {
        Ok(()) => {
            println!("wrote {}", out.display());
            0
        }
        Err(e) => {
            eprintln!("zephyr-island: {}: {e}", out.display());
            1
        }
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn world_json_keeps_up_with_the_level() {
        let repo = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../..");
        let level = repo.join("world/level/aeolia");
        if !level::LevelDir::exists(&level) {
            eprintln!("no baked level at {}: skipped", level.display());
            return;
        }
        let design = repo.join("Packages/ZephyrKit/Sources/ZephyrKit/Resources/Aeolia/aeolia.json");
        let built = super::build(&design, &level).unwrap();
        let saved = std::fs::read_to_string(repo.join("engine/catalog/world.json")).unwrap_or_default();
        assert!(saved == built, "engine/catalog/world.json is behind the level: run scripts/bake-level.sh");
    }
}
