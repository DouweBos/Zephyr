//! The models: every kind Zephyr World names in the order WorldLink numbers them, each drawn by a sent model or a
//! modelled file (never both), and every sent model's geometry sound (Swift `ModelGalleryTests`).

mod common;

use common::repo;
use meshes::models::model_sets;
use meshes::scenery::SceneryKind::{self, *};
use std::collections::BTreeSet;

/// Every kind in WorldLink's byte order; the match makes a new kind fail to compile until it's listed here.
const KINDS: [SceneryKind; 51] = [
    Broadleaf, Shrub, Conifer, Poplar, Rock, House, Windmill, Lighthouse, LampPost, StoneWall, Railing,
    KmMarker, HairpinSign, SummitTower, Pier, Deck, Pylon, Cable,
    Belfry, Chapel, Beacon, Fort, Refuge, MarketHall, SprintBanner, ClimbBanner, Boat, FarHouse,
    SegmentBoard, StartLine, FinishLine, Quay, Parapet, SnowPole, VineBlock, Tussock, Pool,
    Fan, Cow, Sheep, Sailboat, Flag, Bunting, Sails, Horse, Digit,
    ClimbHouse, FarClimbHouse, ClimbFeature, SnowBank, Serac,
];

fn listed(kind: SceneryKind) -> usize {
    match kind {
        Broadleaf | Shrub | Conifer | Poplar | Rock | House | Windmill | Lighthouse | LampPost | StoneWall | Railing
        | KmMarker | HairpinSign | SummitTower | Pier | Deck | Pylon | Cable | Belfry | Chapel | Beacon | Fort | Refuge
        | MarketHall | SprintBanner | ClimbBanner | Boat | FarHouse | SegmentBoard | StartLine | FinishLine | Quay
        | Parapet | SnowPole | VineBlock | Tussock | Pool | Fan | Cow | Sheep | Sailboat | Flag | Bunting | Sails | Horse
        | Digit | ClimbHouse | FarClimbHouse | ClimbFeature | SnowBank | Serac => kind as usize,
    }
}

/// A kind's name as Zephyr World and the sidecars spell it: Swift's case name.
fn name(kind: SceneryKind) -> String {
    let debug = format!("{kind:?}");
    debug[..1].to_lowercase() + &debug[1..]
}

#[test]
fn the_gallery_names_every_kind() {
    for (i, &kind) in KINDS.iter().enumerate() {
        assert_eq!(listed(kind), i, "{kind:?} out of order");
    }
    // modelled.gd names models by the kind's byte (the gallery and the modelled files' sidecars use it); its list must
    // follow the enum's order.
    let text = std::fs::read_to_string(repo().join("world/scripts/modelled.gd")).expect("modelled.gd");
    let line = text.lines().find(|l| l.starts_with("const KINDS := [")).expect("a KINDS line");
    let inner = line.split('[').nth(1).unwrap().split(']').next().unwrap();
    let names: Vec<String> = inner.split(',').map(|s| s.trim().trim_matches('"').to_string()).collect();
    assert_eq!(names, KINDS.iter().map(|&k| name(k)).collect::<Vec<_>>());
}

/// Every kind the world places is drawn: sent as a model, or modelled in world/assets/models (decision 112), whose
/// sidecars name the code model each replaced; never both.
#[test]
fn every_kind_is_sent_or_modelled() {
    let models = repo().join("world/assets/models");
    let mut modelled = BTreeSet::new();
    for category in std::fs::read_dir(&models).unwrap() {
        let folder = category.unwrap().path();
        let Ok(files) = std::fs::read_dir(&folder) else { continue };
        for file in files.map(|f| f.unwrap().path()).filter(|p| p.extension().is_some_and(|e| e == "json")) {
            let text = std::fs::read_to_string(&file).unwrap();
            // The sidecar's `"replaces": "<kind>-<variant>"`, read without a JSON parser.
            let after = text.split("\"replaces\"").nth(1).unwrap_or_else(|| panic!("{} names no code model", file.display()));
            let value = after.split('"').nth(1).expect("a quoted value");
            modelled.insert(value.to_string());
        }
    }
    let (mut sent, mut unsent) = (BTreeSet::new(), BTreeSet::new());
    let sets = model_sets();
    for (kind, variants) in &sets {
        for (v, model) in variants.iter().enumerate() {
            let id = format!("{}-{v}", name(*kind));
            if model.triangle_count() > 0 { sent.insert(id) } else { unsent.insert(id) };
        }
    }
    // A far kind's model is its near kind's far level (FAR_KINDS in modelled.gd).
    for (far, near) in [("farHouse", "house"), ("farClimbHouse", "climbHouse")] {
        let prefix = format!("{near}-");
        let extra: Vec<String> = modelled.iter().filter(|n| n.starts_with(&prefix)).map(|n| format!("{far}{}", &n[near.len()..])).collect();
        modelled.extend(extra);
    }
    let in_sets: BTreeSet<String> = sets.iter().map(|(k, _)| name(*k)).collect();
    for kind in KINDS.iter().map(|&k| name(k)).filter(|n| !in_sets.contains(n)) {
        unsent.insert(format!("{kind}-0"));
    }
    let both: Vec<_> = sent.intersection(&modelled).collect();
    assert!(both.is_empty(), "sent and modelled: {both:?}");
    let undrawn: Vec<_> = unsent.difference(&modelled).collect();
    assert!(undrawn.is_empty(), "drawn by nothing: {undrawn:?}");
    assert!(modelled.len() >= 21, "{} modelled", modelled.len());
}

#[test]
fn every_model_has_geometry() {
    let sets = model_sets();
    let models: Vec<_> = sets.iter().flat_map(|(k, vs)| vs.iter().enumerate().map(move |(v, m)| (format!("{k:?}-{v}"), *m))).collect();
    let sent = meshes::link::models();
    assert!(models.len() >= sent.len());
    for (name, model) in &models {
        for (part, mesh) in model.parts() {
            let n = mesh.positions.len();
            assert!(mesh.indices.len() % 3 == 0 && mesh.indices.iter().all(|&i| (i as usize) < n), "{name} {part}");
        }
    }
}
