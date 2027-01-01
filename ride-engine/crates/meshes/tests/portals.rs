//! Summit Isle's portal gates in the tiles (spec/composites/climb-islands.md): each plaza gate named for its climb,
//! the return and foot gates for Gate Plaza, each veil facing the road riders come and go by, every model shipped.

mod common;

use common::*;
use meshes::place::portals::{facing, gates, ways, CLIMBS, HOME};
use meshes::scenery::SceneryKind as K;

#[test]
fn each_plaza_gate_wears_its_own_climbs_model_and_the_rest_lead_home() {
    let w = world();
    let all = gates(w);
    let design: serde_json::Value =
        serde_json::from_str(&std::fs::read_to_string(repo().join("Packages/ZephyrKit/Sources/ZephyrKit/Resources/Aeolia/aeolia.json")).unwrap()).unwrap();
    let hub: Vec<&str> = design["hub"]["climbs"].as_array().unwrap().iter().map(|c| c.as_str().unwrap()).collect();
    for climb in &hub {
        assert!(CLIMBS.contains(climb), "{climb} has no gate model: add it to scenery_portals.py and portals::CLIMBS");
    }
    let mut named: Vec<usize> = all.iter().map(|g| g.variant).filter(|v| *v != HOME).collect();
    named.sort();
    assert_eq!(named, (0..hub.len()).collect::<Vec<_>>(), "one plaza gate per climb");
    assert_eq!(all.iter().filter(|g| g.variant == HOME).count(), 2 * hub.len(), "a return gate and a foot gate per climb");
    for g in &all {
        let placed = scattered(key0(g.x, g.y));
        for kind in [K::Portal, K::PortalVeil] {
            assert!(
                placed.instances.iter().any(|i| i.kind == kind && i.variant as usize == g.variant && (at(i).0 - g.x).hypot(at(i).1 - g.y) < 0.5),
                "{kind:?} {} stands in its gate at ({:.0}, {:.0})",
                g.variant,
                g.x,
                g.y
            );
        }
    }
}

#[test]
fn each_veil_faces_the_road_riders_come_and_go_by() {
    let w = world();
    for g in gates(w) {
        // Its heading runs on into the gate's spur, the only road that ends there past it; the road riders use is behind.
        let (ax, ay) = (g.x - g.heading.cos() * 6.0, g.y - g.heading.sin() * 6.0);
        let (bx, by) = (g.x + g.heading.cos() * 6.0, g.y + g.heading.sin() * 6.0);
        let on = |x: f64, y: f64| w.map.nearest_road(x, y).map(|h| w.map.roads[h.road].name.clone()).unwrap_or_default();
        assert!(!on(ax, ay).ends_with("Spur"), "the veil at ({:.0}, {:.0}) faces its spur", g.x, g.y);
        assert!(on(bx, by).ends_with("Spur"), "the spur runs on behind the veil at ({:.0}, {:.0}): {}", g.x, g.y, on(bx, by));
    }
}

#[test]
fn every_gate_model_ships() {
    let props = repo().join("world/assets/models/props");
    for variant in 0..=HOME {
        for kind in ["portal", "portalVeil"] {
            let found = std::fs::read_dir(&props).unwrap().any(|e| {
                let p = e.unwrap().path();
                p.extension().is_some_and(|x| x == "json")
                    && std::fs::read_to_string(&p).unwrap().contains(&format!("\"replaces\": \"{kind}-{variant}\""))
            });
            assert!(found, "{kind}-{variant} has a model file");
        }
    }
}

#[test]
fn each_gates_spur_runs_on_as_a_gravel_track_to_a_bench() {
    use world::surface::RoadSurface;
    let w = world();
    let spurs: Vec<_> = w.map.roads.iter().filter(|r| r.name.ends_with("Spur")).collect();
    assert_eq!(spurs.len(), gates(w).len(), "a spur behind every gate");
    for r in spurs {
        let gravel: f64 = r.surfaces.iter().filter(|s| s.surface == RoadSurface::Gravel).map(|s| s.length_m()).sum();
        assert!((gravel - world::hub::TRACK_M).abs() < 0.5, "{} runs on {gravel} m of gravel", r.name);
        // Its far end: the end away from the gate, where the gravel lies.
        let far = if r.surfaces[0].surface == RoadSurface::Gravel { r.samples[0] } else { r.samples[r.samples.len() - 1] };
        let near = scatter_all([key0(far.x, far.y), key0(far.x + 3.0, far.y), key0(far.x - 3.0, far.y), key0(far.x, far.y + 3.0), key0(far.x, far.y - 3.0)]);
        assert!(
            near.iter().any(|i| i.kind == K::HarbourProp && i.variant == 13 && (at(i).0 - far.x).hypot(at(i).1 - far.y) < 3.0),
            "a bench at the end of {}",
            r.name
        );
        let mut keys: Vec<_> = r.samples.iter().flat_map(|s| [key0(s.x - 4.0, s.y - 4.0), key0(s.x + 4.0, s.y + 4.0), key0(s.x - 4.0, s.y + 4.0), key0(s.x + 4.0, s.y - 4.0)]).collect();
        keys.sort_by_key(|k| (k.x, k.y));
        keys.dedup();
        let bollards = scatter_all(keys)
            .iter()
            .filter(|i| i.kind == K::Bollard && r.samples.iter().any(|s| (at(i).0 - s.x).hypot(at(i).1 - s.y) < 12.0))
            .count();
        assert!(bollards >= 2, "{} has {bollards} bollards at its track's mouth", r.name);
    }
}

#[test]
fn each_way_leads_from_its_gate_to_the_gate_riders_come_out_of() {
    let w = world();
    let all = ways(w);
    let hub = CLIMBS.len();
    assert_eq!(all.len(), 2 * hub, "into each climb and back");
    for way in &all {
        assert!(gates(w).contains(&way.into) && gates(w).contains(&way.out), "both ends of {way:?} are gates");
        // A plaza gate leads to a foot gate; a return gate leads back to the climb's gate on the plaza.
        if way.into.variant == HOME {
            assert_ne!(way.out.variant, HOME, "the return at ({:.0}, {:.0}) comes out on the plaza", way.into.x, way.into.y);
        } else {
            assert_eq!(way.out.variant, HOME, "the plaza gate {} comes out at a foot", way.into.variant);
            assert!((way.out.x - way.into.x).hypot(way.out.y - way.into.y) > 1000.0, "its foot is on another island");
        }
    }
    // From 20 m out in front of a gate, the camera looks into that gate; from behind it, into none.
    for way in &all {
        let (c, s) = (way.into.heading.cos(), way.into.heading.sin());
        assert_eq!(facing(&all, way.into.x - c * 20.0, way.into.y - s * 20.0, 150.0), Some(*way));
        assert!(facing(&all, way.into.x + c * 20.0, way.into.y + s * 20.0, 150.0).is_none_or(|f| f.into != way.into));
    }
}
