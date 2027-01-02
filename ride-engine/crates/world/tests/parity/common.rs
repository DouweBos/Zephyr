//! Fixtures and float comparison for the parity tests against Swift's goldens.
use serde_json::Value;
use std::collections::BTreeMap;
use std::path::PathBuf;
use std::sync::{Arc, OnceLock};
use world::climb_data::ClimbData;
use world::{AeoliaDesign, AeoliaLand, WorldMap};

pub fn repo() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../..")
}

pub fn golden(name: &str) -> Value {
    let path = repo().join(format!("ride-engine/tests/golden/world/{name}.json"));
    serde_json::from_slice(&std::fs::read(&path).expect("golden")).expect("golden json")
}

const RESOURCES: &str = "Packages/ZephyrKit/Sources/ZephyrKit/Resources";

/// Aeolia's design as it was when Swift wrote these goldens, its climbs still bridged off the coast: since then they
/// moved deliberately to their own moorings behind Summit Isle's gates, which Swift never built.
pub fn design_text() -> String {
    std::fs::read_to_string(repo().join("ride-engine/tests/golden/world/aeolia.json")).unwrap()
}

pub fn climbs() -> Vec<ClimbData> {
    let dir = repo().join(RESOURCES).join("Climbs");
    let mut names: Vec<_> = std::fs::read_dir(dir).unwrap().map(|e| e.unwrap().path()).collect();
    names.sort();
    names.iter().map(|p| ClimbData::read(&std::fs::read(p).unwrap()).expect("climb")).collect()
}

pub fn land() -> Arc<AeoliaLand> {
    static LAND: OnceLock<Arc<AeoliaLand>> = OnceLock::new();
    LAND.get_or_init(|| Arc::new(AeoliaLand::new(AeoliaDesign::parse(&design_text()).unwrap()))).clone()
}

pub fn map() -> &'static WorldMap {
    static MAP: OnceLock<WorldMap> = OnceLock::new();
    MAP.get_or_init(|| {
        let mut map = WorldMap::new(land(), climbs(), vec![]);
        map.segments = world::segments::place_plans(&frozen_plans(), &map.roads, &map.islands);
        map
    })
}

/// The segment plans as Swift placed them for the goldens: Cobbler's Wall has since moved up the Kalkplateau's scarp.
pub fn frozen_plans() -> Vec<world::segments::Plan> {
    world::segments::PLANS
        .iter()
        .map(|p| {
            let (from, to) = if p.id == "cobblers-wall" { (0.33, 0.53) } else { (p.from, p.to) };
            world::segments::Plan { from, to, ..*p }
        })
        .collect()
}

pub fn f(v: &Value) -> f64 {
    v.as_f64().unwrap_or_else(|| panic!("not a number: {v}"))
}

/// Low land floored at the water table on purpose since the Swift goldens (spec `island-editor.md`, polder ground):
/// where Swift's ground dipped below sea level between a low hollow's posts ours stands at up to half a metre, and a
/// road's bank beside it a little higher, so low ground (under 3 m) may stand up to a metre above Swift's; roads fitted
/// over it shift the ground near them elsewhere by under a millimetre.
pub fn water_table(ours: f64, theirs: f64) -> f64 {
    let raised = ours > theirs && theirs < 3.0 && ours - theirs <= 1.0;
    if raised || (ours - theirs).abs() < 1e-3 { theirs } else { ours }
}

pub fn opt(v: &Value) -> Option<f64> {
    v.as_f64()
}

/// The largest difference seen per quantity, checked against its tolerance at the end.
#[derive(Default)]
pub struct Diffs {
    worst: BTreeMap<String, (f64, f64, String)>,
    mismatches: Vec<String>,
}

impl Diffs {
    pub fn num(&mut self, what: &str, tol: f64, ours: f64, theirs: f64, at: impl FnOnce() -> String) {
        let d = (ours - theirs).abs();
        let d = if d.is_nan() { f64::INFINITY } else { d };
        let entry = self.worst.entry(what.to_string()).or_insert((0.0, tol, String::new()));
        if d > entry.0 {
            *entry = (d, tol, at());
        }
    }

    pub fn eq<T: PartialEq + std::fmt::Debug>(&mut self, what: &str, ours: T, theirs: T, at: impl FnOnce() -> String) {
        if ours != theirs && self.mismatches.len() < 30 {
            self.mismatches.push(format!("{what} at {}: ours {ours:?}, swift {theirs:?}", at()));
        }
    }

    pub fn finish(self) {
        let mut failed = self.mismatches.clone();
        for (what, (d, tol, at)) in &self.worst {
            eprintln!("{what}: worst {d:e} (tolerance {tol:e}) {at}");
            if d > tol {
                failed.push(format!("{what}: {d:e} over {tol:e} at {at}"));
            }
        }
        assert!(failed.is_empty(), "parity failures:\n{}", failed.join("\n"));
    }
}
