//! The island as shipped in ZephyrKit, built into the binary as ZephyrKit bundles it: ZephyrKit's previews read
//! its paved village centres and climb placements whatever design is open.
use std::sync::OnceLock;
use world::AeoliaDesign;
use world::surface::{Centres, village_centres};

pub const TEXT: &str = include_str!("../../../../Packages/ZephyrKit/Sources/ZephyrKit/Resources/Aeolia/aeolia.json");

/// The shipped text, or the file `ZEPHYR_AEOLIA_DESIGN` names, as ZephyrKit's `AeoliaDesign.aeolia` reads it.
pub fn source() -> String {
    std::env::var("ZEPHYR_AEOLIA_DESIGN").ok().and_then(|p| std::fs::read_to_string(p).ok()).unwrap_or_else(|| TEXT.to_string())
}

pub fn design() -> &'static AeoliaDesign {
    static D: OnceLock<AeoliaDesign> = OnceLock::new();
    D.get_or_init(|| AeoliaDesign::parse(&source()).expect("aeolia.json reads"))
}

pub fn centres() -> &'static Centres {
    static C: OnceLock<Centres> = OnceLock::new();
    C.get_or_init(|| village_centres(&design().centres))
}

/// The shipped classic climbs: the hub's, in its gates' order, else those the design bridges.
pub fn placements() -> &'static Vec<String> {
    static P: OnceLock<Vec<String>> = OnceLock::new();
    P.get_or_init(|| match &design().hub {
        Some(hub) => hub.climbs.clone(),
        None => world::climb_island::placements(design()).into_iter().map(|p| p.id).collect(),
    })
}
