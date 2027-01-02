//! Tunnels in the design and the ground (spec/composites/tunnels.md), on the shipped design with the test road
//! (`ride-engine/tests/tunnels/ridgeway.json`) added, with and without its tunnel.
use std::path::PathBuf;
use std::sync::{Arc, OnceLock};
use world::climb_data::ClimbData;
use world::road::Road;
use world::route_library::{from_entry, reversed, Entry};
use world::tunnel::{CROWN_M, LINING_M, PORTAL_ZONE_M};
use world::{AeoliaDesign, AeoliaLand, WorldMap};

const ROAD: &str = "Ridgeway Tunnel Road";

fn repo() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../..")
}

fn climbs() -> Vec<ClimbData> {
    let dir = repo().join("Packages/ZephyrKit/Sources/ZephyrKit/Resources/Climbs");
    let mut names: Vec<_> = std::fs::read_dir(dir).unwrap().map(|e| e.unwrap().path()).collect();
    names.sort();
    names.iter().map(|p| ClimbData::read(&std::fs::read(p).unwrap()).unwrap()).collect()
}

fn build(tunnel: bool) -> WorldMap {
    let text = std::fs::read_to_string(repo().join("Packages/ZephyrKit/Sources/ZephyrKit/Resources/Aeolia/aeolia.json")).unwrap();
    let mut design: serde_json::Value = serde_json::from_str(&text).unwrap();
    let mut road: serde_json::Value =
        serde_json::from_str(&std::fs::read_to_string(repo().join("ride-engine/tests/tunnels/ridgeway.json")).unwrap()).unwrap();
    if !tunnel {
        road.as_object_mut().unwrap().remove("tunnels");
    }
    design["roads"].as_array_mut().unwrap().push(road);
    let design = AeoliaDesign::parse(&design.to_string()).unwrap();
    WorldMap::new(Arc::new(AeoliaLand::new(design)), climbs(), vec![])
}

fn with() -> &'static WorldMap {
    static M: OnceLock<WorldMap> = OnceLock::new();
    M.get_or_init(|| build(true))
}

fn without() -> &'static WorldMap {
    static M: OnceLock<WorldMap> = OnceLock::new();
    M.get_or_init(|| build(false))
}

fn road(map: &WorldMap) -> &Road {
    map.roads.iter().find(|r| r.name == ROAD).unwrap()
}

/// The road's point `metres` along: x, y, height, heading.
fn at(r: &Road, metres: f64) -> (f64, f64, f64, f64) {
    let i = ((metres / world::route::SPACING) as usize).min(r.samples.len() - 2);
    let (a, b) = (r.samples[i], r.samples[i + 1]);
    let t = metres / world::route::SPACING - i as f64;
    (a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.elevation_m + (b.elevation_m - a.elevation_m) * t, (b.y - a.y).atan2(b.x - a.x))
}

#[test]
fn a_tunnel_keeps_the_hill_over_its_road() {
    let (map, r) = (with(), road(with()));
    let t = &r.tunnels[0];
    assert!((t.start_m - 2300.0).abs() <= 10.0 && (t.end_m - 3900.0).abs() <= 10.0, "{t:?}");
    let mut m = t.start_m + PORTAL_ZONE_M;
    while m <= t.end_m - PORTAL_ZONE_M {
        let (x, y, road_m, _) = at(r, m);
        let ground = map.height(x, y);
        assert!(ground > road_m + CROWN_M + LINING_M, "at {m} m the ground {ground:.1} isn't over the roof, road {road_m:.1}");
        // Away from the portals' cuttings, the hill as the land has it, not pulled down to the road.
        if t.depth(m) > 80.0 {
            assert!((ground - map.land().height(x, y)).abs() < 6.0, "at {m} m the ground {ground:.1} moved from the land's");
        }
        m += 50.0;
    }
    // Without the tunnel the road cuts the hill down to itself.
    let plain = road(without());
    let (x, y, road_m, _) = at(plain, 3100.0);
    assert!((without().height(x, y) - road_m).abs() < 1.0);
}

#[test]
fn a_tunnels_road_runs_under_the_hill_from_its_portals() {
    let (r, plain) = (road(with()), road(without()));
    let t = &r.tunnels[0];
    let (_, _, inside, _) = at(r, 3100.0);
    let (_, _, over, _) = at(plain, 3100.0);
    assert!(inside < over - 20.0, "under the hill at {inside:.1}, over it at {over:.1}");
    let (i0, i1) = ((t.start_m / 10.0) as usize, (t.end_m / 10.0) as usize);
    for w in r.samples[i0..=i1].windows(2) {
        let grade = ((w[1].elevation_m - w[0].elevation_m) / (w[1].x - w[0].x).hypot(w[1].y - w[0].y)).abs();
        assert!(grade <= 0.05 + 1e-6, "grade {grade:.3} in the tunnel");
    }
}

#[test]
fn the_cutting_narrows_to_a_notch_at_each_portal() {
    let (map, r) = (with(), road(with()));
    let t = &r.tunnels[0];
    for (out, inward) in [(t.start_m - 3.0, -1.0), (t.end_m + 3.0, 1.0)] {
        let (x, y, road_m, heading) = at(r, out);
        let hit = map.nearest_road(x, y).unwrap();
        assert!(hit.notch > 0.9, "notch {} just out of the portal", hit.notch);
        // The notch's walls stand close beside the road, where an open cutting would still be flat.
        let side = r.half_width + 6.0;
        for s in [1.0, -1.0] {
            let (px, py) = (x + heading.sin() * side * s, y - heading.cos() * side * s);
            assert!(map.height(px, py) > road_m + 2.0, "the wall {side} m off at {out} m is {:.1} over the road", map.height(px, py) - road_m);
        }
        let (fx, fy, _, _) = at(r, out + inward * 60.0);
        assert_eq!(map.nearest_road(fx, fy).unwrap().notch, 0.0);
    }
}

#[test]
fn a_route_knows_where_its_tunnels_are() {
    let map = with();
    let entry = Entry { id: "t".into(), name: "t".into(), style: Default::default(), stops: vec!["ridge-foot".into(), "north-bay".into()] };
    let forward = from_entry(map, &entry).unwrap();
    let t = &road(map).tunnels[0];
    assert_eq!(forward.tunnels.len(), 1);
    let scale = forward.length_m() / road(map).length_m();
    assert!((forward.tunnels[0].start_m - t.start_m * scale).abs() < 15.0, "{:?}", forward.tunnels);
    assert!(forward.tunnel_at((t.start_m + t.end_m) / 2.0 * scale).is_some());
    assert!(forward.tunnel_at(t.start_m * scale - 100.0).is_none());
    let back = reversed(map, &forward);
    assert_eq!(back.tunnels.len(), 1);
    let (s, e) = (back.tunnels[0].start_m, back.tunnels[0].end_m);
    assert!((s - (back.length_m() - forward.tunnels[0].end_m)).abs() < 15.0 && s < e, "{:?}", back.tunnels);
}

#[test]
fn the_ground_meets_each_portal_faces_top() {
    use world::tunnel::{FACE_HIGH_M, FACE_LOW_M};
    let (map, r) = (with(), road(with()));
    let t = &r.tunnels[0];
    for (face, inward, start) in [(t.start_m - 3.0, 1.0, true), (t.end_m + 3.0, -1.0, false)] {
        let top = map.portal_face_top(map.roads.iter().position(|x| x.name == ROAD).unwrap(), t, start);
        assert!((FACE_LOW_M[0]..=FACE_HIGH_M[0]).contains(&top), "a face {top:.1} m high");
        let (x, y, road_m, heading) = at(r, face + inward * 3.0);
        for s in [0.0, 3.0, -3.0, 6.0] {
            let (px, py) = (x + heading.sin() * s, y - heading.cos() * s);
            let over = map.height(px, py) - road_m;
            // At the back of the face's body the ground stands at its top: neither open over it nor buried past it.
            assert!((over - (top - 0.3)).abs() < 0.8, "{over:.1} m over the road {s} m off, the face {top:.1} m high");
        }
        // The notch runs on into the face's first metre, so no ground leans out in front of it.
        let mr = map.roads.iter().find(|x| x.name == ROAD).unwrap();
        let clear = world::tunnel::clear_half_width(mr.half_width, mr.shoulder_at(t.start_m));
        for s in [0.0, clear + 1.0, -clear - 2.5] {
            let (x, y, road_m, heading) = at(r, face + inward * 0.5);
            let over = map.height(x + heading.sin() * s, y - heading.cos() * s) - road_m;
            assert!(over < top - 3.0, "{over:.1} m over the road in the face's first metre, {s:.1} m off");
        }
    }
    // The entrance's hill stands high, the exit's low: one face reaches up, the other has the ground built up to it.
    let raw = |m: f64| {
        let (x, y, h, _) = at(r, m);
        map.terrain(x, y) - h
    };
    assert!(raw(t.start_m - 3.0) > FACE_LOW_M[0] && raw(t.end_m + 3.0) < FACE_LOW_M[0]);
}
