//! Each road class's edges as the world builds them, and Aeolia's own crossings: stone bridges over its water and a
//! gallery near the col (Swift `RoadEdgeTests`, `AeoliaBridgeTests`).

mod common;

use common::*;
use meshes::place::aeolia_bridges::gallery_stretch;
use meshes::place::common::point;
use meshes::place::road_edges::{bend_turn, BEND_CLEAR_TURN};
use meshes::place::scenery::rock_spread_m;
use meshes::scenery::{SceneryInstance, SceneryKind as K};
use meshes::simd::{length, v3};
use world::road::RoadClass;

/// The scenery of the near tiles under every `step`th sample of a road.
fn edges(name: &str, step: usize) -> Vec<SceneryInstance> {
    let road = road(name);
    scatter_all((0..road.samples.len()).step_by(step).map(|i| key0(road.samples[i].x, road.samples[i].y)))
}

#[test]
fn each_class_has_its_edges() {
    let col = [edges("Col du Vent, south side", 40), edges("Col du Vent, east side", 40)].concat();
    assert!(col.iter().filter(|i| i.kind == K::SnowPole).count() > 20, "snow poles up the col");
    assert!(col.iter().any(|i| i.kind == K::Parapet && i.variant < 2), "parapets on the drops");
    let lanes = [edges("Vine Lane", 20), edges("Coombe Lane", 20)].concat();
    assert!(lanes.iter().filter(|i| i.kind == K::Shrub).count() > 50, "hedgerows");
    assert!(lanes.iter().any(|i| i.kind == K::StoneWall), "dry-stone walls");
    let coast = [edges("Corniche", 20), edges("Cliff Road", 20)].concat();
    assert!(coast.iter().any(|i| i.kind == K::Parapet && i.variant == 2), "a wall on the sea side");
}

#[test]
fn shrubs_and_boulders_keep_off_the_tarmac() {
    let w = world();
    let near = [
        edges("Vine Lane", 20),
        edges("Coombe Lane", 20),
        edges("Col du Vent, south side", 40),
        edges("Col du Vent, east side", 40),
    ]
    .concat();
    let mut checked = 0;
    for item in near.iter().filter(|i| i.kind == K::Shrub || i.kind == K::Rock) {
        let reach = if item.kind == K::Shrub { 1.6 } else { rock_spread_m(item.variant as usize) };
        let (x, y) = at(item);
        let Some(road) = w.map.nearest_road(x, y) else { continue };
        if road.bridge {
            continue;
        }
        let c = item.transform.cols[0];
        let scale = length(v3(c.x, c.y, c.z)) as f64;
        assert!(road.distance_m - road.half_width - reach * scale > 0.1, "{:?} at {}, {} reaches the road", item.kind, x as i64, y as i64);
        checked += 1;
    }
    assert!(checked > 50, "{checked} checked");
}

#[test]
fn the_inside_of_a_lane_bend_keeps_a_clear_verge() {
    let w = world();
    let island = island("koppenberg");
    let lanes = w.map.roads.iter().filter(|r| {
        r.road_class == RoadClass::Lane && (r.to == island.top_junction() || r.name == "Vine Lane" || r.name == "Coombe Lane")
    });
    let mut bends = 0;
    for road in lanes {
        let mut k = 0;
        loop {
            let metres = 40.0 + k as f64 * 10.0;
            k += 1;
            if metres >= road.length_m() - 40.0 {
                break;
            }
            let turn = bend_turn(road, metres);
            if turn.abs() <= BEND_CLEAR_TURN {
                continue;
            }
            let p = point(road, metres);
            // A point on the inside verge, 2 m past the tarmac's edge.
            let side = if turn > 0.0 { -1.0 } else { 1.0 };
            let out = (road.half_width + 2.0) * side;
            let inside = (p.x + p.heading.sin() * out, p.y - p.heading.cos() * out);
            let crowding = scattered(key0(p.x, p.y))
                .instances
                .iter()
                .filter(|i| i.kind == K::Shrub && {
                    let (x, y) = at(i);
                    (x - inside.0).hypot(y - inside.1) < 2.0
                })
                .count();
            assert_eq!(crowding, 0, "{} at {} m", road.name, metres as i64);
            bends += 1;
        }
    }
    assert!(bends > 5, "{bends} bends");
}

#[test]
fn hairpins_are_walled_round_their_outside() {
    let w = world();
    let island = island("alpe-dhuez");
    let road = w.map.roads.iter().find(|r| r.to == island.top_junction()).expect("the Alpe's road");
    let bends = road.hairpins();
    let mut walled = 0;
    for bend in &bends {
        let s = road.samples[bend.index];
        let (a, b) = (road.samples[bend.index - 1], road.samples[bend.index + 1]);
        let heading = (b.y - a.y).atan2(b.x - a.x);
        let outside = (s.x + heading.sin() * bend.turn * 10.0, s.y - heading.cos() * bend.turn * 10.0);
        let tile = scattered(key0(s.x, s.y));
        let walls = tile.instances.iter().filter(|i| i.kind == K::Parapet && i.variant == 0);
        if walls.into_iter().any(|i| {
            let (x, y) = at(i);
            (x - outside.0).hypot(y - outside.1) < 25.0
        }) {
            walled += 1;
        }
    }
    assert!(walled >= bends.len() * 3 / 4, "{walled} of {} hairpins walled", bends.len());
}

/// What a near tile places within 30 m of a map point.
fn near(x: f64, y: f64) -> Vec<SceneryInstance> {
    scattered(key0(x, y))
        .instances
        .iter()
        .filter(|i| {
            let (ix, iy) = at(i);
            (ix - x).hypot(iy - y) < 30.0
        })
        .copied()
        .collect()
}

#[test]
fn every_crossing_has_a_bridge() {
    let w = world();
    let (mut crossings, mut built) = (0, 0);
    for road in w.map.roads.iter().filter(|r| !w.map.decks.contains_key(&r.id)) {
        for &(start, end) in &road.bridges {
            crossings += 1;
            let p = point(road, (start + end) / 2.0);
            // A deck under the road and a parapet each side.
            if near(p.x, p.y).iter().filter(|i| i.kind == K::Deck && i.variant == 1).count() >= 3 {
                built += 1;
            }
        }
    }
    assert!(crossings > 10, "{crossings} crossings");
    assert_eq!(built, crossings, "{built} of {crossings} crossings bridged");
}

#[test]
fn a_gallery_roofs_the_col_road() {
    let w = world();
    let gallery = gallery_stretch(w).expect("a gallery");
    assert!(gallery.end - gallery.start >= 80.0);
    let p = point(&w.map.roads[gallery.road], (gallery.start + gallery.end) / 2.0);
    assert!(p.elevation > 560.0);
    let near = near(p.x, p.y);
    assert!(near.iter().any(|i| i.kind == K::Pier && i.variant == 0), "pillars along the drop");
    assert!(near.iter().filter(|i| i.kind == K::Deck && i.variant == 0).count() >= 4, "roof and wall");
    assert!(!near.iter().any(|i| i.kind == K::SnowPole || i.kind == K::Parapet), "nothing of the open road inside it");
}

#[test]
fn road_classes_pack_into_the_mesh() {
    use meshes::road_profile::{across, packed_u};
    use world::surface::RoadSurface;
    // The road shader's unpacking: 20 per surface, 8 surfaces per class.
    let unpack = |u: f32| {
        let index = ((u + 10.0) / 20.0).floor() as i64;
        (u - 20.0 * index as f32, (index % 8) as usize, (index / 8) as usize)
    };
    for (c, class) in RoadClass::ALL.iter().enumerate() {
        for (k, surface) in RoadSurface::ALL.iter().enumerate() {
            for offset in [-6.9, -2.0, 0.0, 3.1, 7.0] {
                let (o, s, cl) = unpack(packed_u(offset, *surface, *class));
                // Concrete packs as asphalt in the classes past the last.
                // Gravel's other grades pack in gravel's slot in their own classes, GRAVEL_CLASS on (no track: + 0).
                let (c, k) = if *surface == RoadSurface::Concrete {
                    (c + meshes::road_profile::CONCRETE_CLASS as usize, 0)
                } else if surface.is_gravel() && *surface != RoadSurface::Gravel {
                    ((meshes::road_profile::GRAVEL_CLASS + meshes::road_profile::grade_index(*surface) * 3) as usize, 3)
                } else {
                    (c, k)
                };
                assert!(cl == c && s == k && (o as f64 - offset).abs() < 0.001, "{class:?} {surface:?} {offset}");
            }
        }
    }
    // Every class's cross-section has the same columns, so the road blends from one to the next.
    let columns: std::collections::BTreeSet<usize> =
        RoadClass::ALL.iter().flat_map(|c| RoadSurface::ALL.iter().map(move |s| across(*s, *c).len())).collect();
    assert_eq!(columns.len(), 1);
    // A doubletrack's and a narrow track's grade and class decode as the shader does: (class - 20) / 3, (class - 20) % 3.
    for (class, track) in [(RoadClass::Doubletrack, 1), (RoadClass::NarrowTrack, 2)] {
        for surface in RoadSurface::GRAVEL {
            let (_, s, cl) = unpack(packed_u(0.0, surface, class));
            let g = cl as i64 - meshes::road_profile::GRAVEL_CLASS;
            assert_eq!((s, g / 3, g % 3), (3, meshes::road_profile::grade_index(surface), track), "{class:?} {surface:?}");
        }
    }
}
