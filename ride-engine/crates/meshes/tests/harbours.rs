//! The harbours and the sea's life in the tiles: boats moored along the quays with their props and lights, the lanes
//! boats sail out on, sails at sea and the birds' haunts (spec `world-life.md`).

mod common;

use common::*;
use meshes::place::harbours::{haunts, moored, sail_spots, Haunt, MOORED_GAP_M};
use meshes::place::sea::{open, sea, CLEAR_M, DEEP_M};
use meshes::scenery::{SceneryKind as K, TileScenery};
use meshes::tiles;
use world::landmarks::LandmarkKind;

#[test]
fn every_harbour_has_moored_boats_props_and_lights() {
    let w = world();
    let s = sea(w);
    let names: Vec<&str> = s.harbours.iter().map(|h| h.name.as_str()).collect();
    assert_eq!(names.len(), 3, "Havenmouth with its quay, North Bay and West Hook: {names:?}");
    for h in &s.harbours {
        let near = moored(w).iter().filter(|m| (m.x - h.town.0).hypot(m.y - h.town.1) < 1600.0).count();
        assert!(near >= 3, "{} has {near} moored boats", h.name);
        let lights = h.mouth.expect("a mouth");
        let mut placed = 0;
        for (x, y) in lights {
            placed += scattered(key0(x, y)).instances.iter().filter(|i| i.kind == K::HarbourLight).count();
            assert!(w.map.land().inland(x, y) > 0.0, "{}'s light stands on land", h.name);
        }
        assert!(placed >= 2, "{} has its two lights", h.name);
    }
    let boat = moored(w)[0];
    let tile = scattered(key0(boat.x, boat.y));
    assert!(tile.instances.iter().any(|i| i.kind == K::Boat));
    let props: usize = moored(w).iter().map(|m| scattered(key0(m.quay.0, m.quay.1)).instances.iter().filter(|i| i.kind == K::HarbourProp).count()).sum();
    assert!(props > 0);
}

#[test]
fn moored_boats_float_clear_of_each_other() {
    let w = world();
    let boats = moored(w);
    let theirs: Vec<(f64, f64)> = w.landmarks().iter().filter(|m| m.kind == LandmarkKind::Boat).map(|m| (m.x, m.y)).collect();
    for (k, a) in boats.iter().enumerate() {
        assert!(w.map.terrain(a.x, a.y) < -1.2, "boat {k} afloat");
        for b in &boats[k + 1..] {
            assert!((a.x - b.x).hypot(a.y - b.y) >= MOORED_GAP_M);
        }
        for t in &theirs {
            assert!((a.x - t.0).hypot(a.y - t.1) >= MOORED_GAP_M);
        }
    }
}

#[test]
fn lanes_stay_on_open_water() {
    let w = world();
    let s = sea(w);
    assert!(s.lanes.len() >= 9, "{} lanes", s.lanes.len());
    assert!(s.lanes.iter().any(|l| l.class == meshes::place::sea::LaneClass::Ferry));
    for (k, lane) in s.lanes.iter().enumerate() {
        for p in lane.points.windows(2) {
            let len = (p[1].0 - p[0].0).hypot(p[1].1 - p[0].1);
            let steps = (len / 5.0).ceil() as usize;
            for i in 0..=steps {
                let t = i as f64 / steps as f64;
                let (x, y) = (p[0].0 + (p[1].0 - p[0].0) * t, p[0].1 + (p[1].1 - p[0].1) * t);
                assert!(open(w, x, y, CLEAR_M - 1.0), "lane {k} touches land at {x:.0}, {y:.0}");
                assert!(w.map.terrain(x, y) < -DEEP_M);
            }
        }
    }
}

#[test]
fn lanes_are_the_same_every_time() {
    let w = world();
    let a = sea(w);
    let res = repo().join("Packages/ZephyrKit/Sources/ZephyrKit/Resources");
    let mut names: Vec<_> = std::fs::read_dir(res.join("Climbs")).unwrap().map(|e| e.unwrap().path()).collect();
    names.sort();
    let climbs: Vec<Vec<u8>> = names.iter().map(|p| std::fs::read(p).unwrap()).collect();
    let b = meshes::World::from_design(&std::fs::read_to_string(res.join("Aeolia/aeolia.json")).unwrap(), &climbs).unwrap();
    let c = sea(&b);
    assert_eq!(a.lanes.len(), c.lanes.len());
    for (x, y) in a.lanes.iter().zip(&c.lanes) {
        assert_eq!(x.points, y.points);
        assert_eq!(x.phase_s, y.phase_s);
    }
    // And a lane's stretches through the tiles add up to the lane, whichever tiles carry them.
    let lane = &a.lanes[0];
    let mut covered = 0.0;
    let mut keys = std::collections::BTreeSet::new();
    for p in &lane.points {
        for dx in -1..=1 {
            for dy in -1..=1 {
                let k = key0(p.0, p.1);
                keys.insert(tiles::TileKey::new(0, k.x + dx, k.y + dy));
            }
        }
    }
    for p in lane.points.windows(2) {
        let len = (p[1].0 - p[0].0).hypot(p[1].1 - p[0].1);
        for i in 0..(len / 100.0).ceil() as usize {
            let t = (i as f64 + 0.5) / (len / 100.0).ceil();
            let k = key0(p[0].0 + (p[1].0 - p[0].0) * t, p[0].1 + (p[1].1 - p[0].1) * t);
            keys.insert(k);
        }
    }
    for k in keys {
        let mut out = TileScenery::default();
        meshes::place::harbours::sea_life(k, w, &mut out);
        for i in out.instances.iter().filter(|i| i.kind == K::SeaLane && i.transform.cols[1].y == lane.length() as f32) {
            let run = i.transform.cols[0];
            if i.transform.cols[2].z == lane.phase_s as f32 {
                covered += (run.x as f64).hypot(run.z as f64);
            }
        }
    }
    assert!((covered - lane.length()).abs() < 1.0, "stretches cover {covered:.1} of {:.1}", lane.length());
}

#[test]
fn distant_sails_are_on_open_water() {
    let w = world();
    let lanes = &sea(w).lanes;
    let mut found = 0;
    for cx in -30..20 {
        for cy in -16..16 {
            if let Some((x, y, heading)) = sail_spots(w, lanes, cx, cy) {
                let (ox, oy) = world::life::sailing_centre(x, y, heading);
                assert!(world::life::open_water(ox, oy, &w.map));
                found += 1;
            }
        }
    }
    assert!(found > 20, "{found} sails");
    // A level-2 tile out at sea carries one, a level-3 none.
    let any_far = (-12..8).flat_map(|x| (-8..8).map(move |y| tiles::TileKey::new(2, x, y))).any(|k| {
        let mut out = TileScenery::default();
        meshes::place::harbours::sea_life(k, w, &mut out);
        out.instances.iter().any(|i| i.kind == K::Sailboat)
    });
    assert!(any_far);
}

#[test]
fn birds_haunt_harbours_cliffs_fields_and_lakes() {
    let w = world();
    let mut kinds = std::collections::BTreeMap::new();
    let mut tiles_seen = 0;
    // The west's coast round Gull Head and the Cove, the polder and Isle Mere, and Havenmouth.
    let areas = [((-23500.0, -9000.0), (-17000.0, 3000.0)), ((-17000.0, -1000.0), (-12000.0, 4000.0)), ((-1000.0, -9500.0), (1500.0, -7500.0))];
    for ((x0, y0), (x1, y1)) in areas {
        let mut x = x0;
        while x < x1 {
            let mut y = y0;
            while y < y1 {
                let key = key0(x, y);
                let mut out = TileScenery::default();
                haunts(key, w, &mut out);
                let mut again = TileScenery::default();
                haunts(key, w, &mut again);
                assert_eq!(out, again, "a tile's haunts are the same every time");
                for i in out.instances.iter().filter(|i| i.kind == K::Birds) {
                    *kinds.entry(i.variant).or_insert(0) += 1;
                    if i.variant == Haunt::Ducks as u8 || i.variant == Haunt::Swans as u8 {
                        let (x, y) = at(i);
                        let lake = w.map.land().lakes.iter().find(|l| l.shape.signed_distance(x, y).0 > 0.0);
                        assert!(lake.is_some_and(|l| l.shape.signed_distance(x, y).0 >= 30.0), "waterfowl inside the shore");
                    }
                }
                tiles_seen += 1;
                y += 256.0;
            }
            x += 256.0;
        }
    }
    assert!(tiles_seen > 100);
    for kind in [Haunt::HarbourGulls, Haunt::CoastGulls, Haunt::Gannets, Haunt::Finches, Haunt::Ducks, Haunt::Geese] {
        assert!(kinds.get(&(kind as u8)).is_some_and(|&n| n > 0), "{kind:?} haunts: {kinds:?}");
    }
}


#[test]
fn harbour_fronts_have_railings_on_their_quays_and_benches_facing_the_sea() {
    // `HarbourProp` 12 and 13: the promenade railing and the seafront bench (`world/tools/scenery_seafront.py`).
    let w = world();
    let s = sea(w);
    for h in &s.harbours {
        let (tx, ty) = h.town;
        let mut keys = Vec::new();
        for dx in -3..=3 {
            for dy in -3..=3 {
                keys.push(key0(tx + dx as f64 * 256.0, ty + dy as f64 * 256.0));
            }
        }
        let all = scatter_all(keys);
        let at = |i: &meshes::scenery::SceneryInstance| {
            let o = i.transform.cols[3];
            (o.x as f64, -o.z as f64, o.y as f64)
        };
        let railings: Vec<_> = all.iter().filter(|i| i.kind == K::HarbourProp && i.variant == 12).map(at).collect();
        let benches: Vec<_> = all.iter().filter(|i| i.kind == K::HarbourProp && i.variant == 13).collect();
        assert!(railings.len() >= 10, "{} has {} railing pieces", h.name, railings.len());
        assert!(benches.len() >= 5, "{} has {} benches", h.name, benches.len());
        for &(x, y, z) in &railings {
            let r = w.map.nearest_road(x, y).expect("a road");
            assert!(r.distance_m - r.half_width > 3.0, "{}'s railing at {x:.0},{y:.0} stands {:.1} m off the road", h.name, r.distance_m - r.half_width);
            assert!(moored(w).iter().all(|m| (m.x - x).hypot(m.y - y) > 4.0), "{}'s railing at {x:.0},{y:.0} blocks a moored boat", h.name);
            assert!(z > w.map.terrain(x, y), "{}'s railing at {x:.0},{y:.0} is sunk", h.name);
        }
        for b in benches {
            let (x, y, _) = at(b);
            // The bench's front (local -z) looks out to the water within 40 m.
            let front = b.transform.cols[2];
            let (fx, fy) = (-front.x as f64, front.z as f64);
            let n = fx.hypot(fy);
            let sea_ahead = (1..=20).any(|k| w.map.terrain(x + fx / n * k as f64 * 2.0, y + fy / n * k as f64 * 2.0) < world::land::SEA_LEVEL);
            assert!(sea_ahead, "{}'s bench at {x:.0},{y:.0} looks away from the sea", h.name);
        }
    }
}

#[test]
fn the_ferris_wheel_stands_on_havenmouths_seafront_face_on_to_the_street() {
    // `HarbourProp` 11, the ferris wheel's stand: one, on the seafront by the first harbour, where the harbour crit
    // rides; its 9 m deep stand clear of the street's paving, its face (local -z) running along the street.
    let w = world();
    let (tx, ty) = (0.0, -8400.0);
    let mut keys = Vec::new();
    for dx in -2..=2 {
        for dy in -2..=2 {
            keys.push(key0(tx + dx as f64 * 256.0, ty + dy as f64 * 256.0));
        }
    }
    let wheels: Vec<_> = scatter_all(keys).into_iter().filter(|i| i.kind == K::HarbourProp && i.variant == 11).collect();
    assert_eq!(wheels.len(), 1, "one ferris wheel by Havenmouth");
    let o = wheels[0].transform.cols[3];
    let (x, y) = (o.x as f64, -o.z as f64);
    assert!((x - tx).hypot(y - ty) < 400.0, "the wheel at {x:.0},{y:.0} stands on Havenmouth's front");
    let r = w.map.nearest_road(x, y).expect("a road");
    let road = &w.map.roads[r.road];
    let paving = r.half_width + road.shoulder_at(r.along_m);
    assert!(r.distance_m - paving > 4.6 + 1.4, "the wheel's stand reaches within {:.1} m of the paving", r.distance_m - paving - 4.6);
    assert!(r.distance_m - paving < 12.0, "the wheel stands {:.1} m back, in full view of the street", r.distance_m - paving);
    let front = wheels[0].transform.cols[2];
    let (fx, fy) = (-front.x as f64, front.z as f64);
    let across = (fx * r.heading.sin() - fy * r.heading.cos()).abs() / fx.hypot(fy);
    assert!(across < 0.2, "the wheel's face runs along the street ({across:.2})");
}
