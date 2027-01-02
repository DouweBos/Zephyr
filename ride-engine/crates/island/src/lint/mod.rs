//! `lint`: docs/MAP-DESIGN.md's checklist as code. Each finding names its check, where it is (km) and a fix to try.
//! The outline, regions and network checks measure the design on a 50 m grid; real and locked things are exempt
//! where the checklist exempts real places.
pub mod network;
pub mod outline;
pub mod raster;
pub mod regions;

use crate::json::Json;
use crate::locks::{self, Flags};
use raster::Raster;
use serde_json::Value;
use world::AeoliaDesign;

/// Metres a grid cell.
pub const CELL_M: f64 = 50.0;

/// The checks, in the checklist's order, with what each looks for.
pub const CHECKS: [(&str, &str); 10] = [
    ("straight-coast", "a straight coast run over 1 km that isn't a dyke, quay or real coast"),
    ("straight-edge", "a straight region border on land over 1 km, not along a dyke road or canal"),
    ("appendage", "land joined to the island by a neck narrow beside the lobe behind it"),
    ("ribbon", "land between two waters narrower than 600 m for over 1 km"),
    ("share", "one kind of country over a quarter of the land"),
    ("climate-buffer", "clashing climates closer than 3 km"),
    ("window-spacing", "two real windows closer than 1 km"),
    ("blob", "a region whose border on land is a smooth rounded blob"),
    ("gravel", "a gravel dead end, or gravel passing close by a junction it doesn't use"),
    ("lagoon-mouth", "a lagoon whose mouth to the sea is under 500 m"),
];

#[derive(Clone, Debug)]
pub struct Finding {
    pub check: &'static str,
    pub error: bool,
    pub subject: String,
    /// Where, km.
    pub at: (f64, f64),
    pub message: String,
    pub fix: String,
}

impl Finding {
    pub fn error(check: &'static str, subject: impl Into<String>, at: (f64, f64), message: String, fix: String) -> Self {
        Finding { check, error: true, subject: subject.into(), at, message, fix }
    }
    pub fn warning(check: &'static str, subject: impl Into<String>, at: (f64, f64), message: String, fix: String) -> Self {
        Finding { check, error: false, subject: subject.into(), at, message, fix }
    }
    fn json(&self) -> Json {
        Json::object(vec![
            ("check", Json::str(self.check)),
            ("severity", Json::str(if self.error { "error" } else { "warning" })),
            ("subject", Json::str(&self.subject)),
            ("at", Json::numbers(&[round3(self.at.0), round3(self.at.1)])),
            ("message", Json::str(&self.message)),
            ("fix", Json::str(&self.fix)),
        ])
    }
}

pub fn round3(v: f64) -> f64 {
    (v * 1000.0).round() / 1000.0
}

/// The design laid on the grid: land, water and which region owns each cell.
pub struct Map {
    pub design: AeoliaDesign,
    pub doc: Value,
    pub grid: Raster,
    /// The main coast and the islets.
    pub land: Vec<bool>,
    pub lakes: Vec<bool>,
    /// The region drawn at each land cell (the heaviest, the later on a tie), or none for the default.
    pub owner: Vec<Option<usize>>,
    pub coast: Vec<(f64, f64, String, Flags)>,
}

impl Map {
    pub fn new(design: AeoliaDesign, doc: Value, cell: f64) -> Self {
        let e = design.extent.unwrap_or_else(|| {
            let d = world::land::DEFAULT_EXTENT;
            [d.min_x / 1000.0, d.min_y / 1000.0, d.max_x / 1000.0, d.max_y / 1000.0]
        });
        let grid = Raster::new(e, cell);
        let mut land = vec![false; grid.len()];
        let ring = |c: &[world::design::CoastPoint]| c.iter().map(|p| (p.x, p.y)).collect::<Vec<_>>();
        grid.fill(&ring(&design.coast), &mut land, true);
        for islet in &design.islets {
            grid.fill(&ring(&islet.coast), &mut land, true);
        }
        let mut lakes = vec![false; grid.len()];
        for lake in &design.lakes {
            grid.fill(&points(&lake.polygon), &mut lakes, true);
        }
        let mut weight = vec![0.0f64; grid.len()];
        let mut owner = vec![None; grid.len()];
        for (k, r) in design.regions.iter().enumerate() {
            let mut inside = vec![false; grid.len()];
            grid.fill(&points(&r.polygon), &mut inside, true);
            for i in 0..grid.len() {
                if inside[i] && land[i] && r.weight >= weight[i] {
                    weight[i] = r.weight;
                    owner[i] = Some(k);
                }
            }
        }
        let coast = locks::coast(&doc);
        Map { design, doc, grid, land, lakes, owner, coast }
    }

    pub fn is_land(&self, x: f64, y: f64) -> bool {
        self.grid.at(x, y).is_some_and(|i| self.land[i])
    }
    /// The sea: off the land, inside the map.
    pub fn sea(&self) -> Vec<bool> {
        self.land.iter().map(|l| !l).collect()
    }
    /// Sea and lakes.
    pub fn water(&self) -> Vec<bool> {
        self.land.iter().zip(&self.lakes).map(|(l, k)| !l || *k).collect()
    }
}

pub fn points(p: &[Vec<f64>]) -> Vec<(f64, f64)> {
    p.iter().filter(|q| q.len() >= 2).map(|q| (q[0], q[1])).collect()
}

/// Runs the checks (all, or those named), in the checklist's order.
pub fn lint(design: AeoliaDesign, doc: Value, only: Option<&[String]>) -> Vec<Finding> {
    let map = Map::new(design, doc, CELL_M);
    let wants = |c: &str| only.is_none_or(|o| o.iter().any(|n| n == c));
    let mut out = Vec::new();
    if wants("straight-coast") {
        out.extend(outline::straight_coast(&map));
    }
    if wants("straight-edge") {
        out.extend(regions::straight_edges(&map));
    }
    if wants("appendage") {
        out.extend(outline::appendages(&map));
    }
    if wants("ribbon") {
        out.extend(outline::ribbons(&map));
    }
    if wants("share") {
        out.extend(regions::shares(&map));
    }
    if wants("climate-buffer") {
        out.extend(regions::climate_buffers(&map));
    }
    if wants("window-spacing") {
        out.extend(network::window_spacing(&map));
    }
    if wants("blob") {
        out.extend(regions::blobs(&map));
    }
    if wants("gravel") {
        out.extend(network::gravel(&map));
    }
    if wants("lagoon-mouth") {
        out.extend(outline::lagoon_mouths(&map));
    }
    out
}

/// The answer `lint` gives: ok when nothing is an error, every finding, and a count per check.
pub fn report(found: &[Finding]) -> Json {
    let errors = found.iter().filter(|f| f.error).count();
    let counts = CHECKS.iter().map(|(c, _)| (c.to_string(), Json::num(found.iter().filter(|f| f.check == *c).count() as f64))).collect();
    Json::object(vec![
        ("ok", Json::bool(errors == 0)),
        ("errors", Json::num(errors as f64)),
        ("warnings", Json::num((found.len() - errors) as f64)),
        ("checks", Json::new(crate::json::Value::Object(counts))),
        ("findings", Json::array(found.iter().map(Finding::json).collect())),
    ])
}
