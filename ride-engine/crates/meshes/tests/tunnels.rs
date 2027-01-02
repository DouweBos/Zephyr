//! A tunnel's tiles (spec/composites/tunnels.md): the ground holed at its portals, its portals, lining and lamps,
//! nothing else of the roadside in it, and its line for the minimap; on the shipped design with the test road.
mod common;

use common::repo;
use meshes::scenery::{SceneryInstance, SceneryKind as K};
use meshes::{minimap, tiles, TileKey, World};
use std::collections::BTreeSet;
use std::sync::OnceLock;

fn world() -> &'static World {
    static W: OnceLock<World> = OnceLock::new();
    W.get_or_init(|| {
        let res = repo().join("Packages/ZephyrKit/Sources/ZephyrKit/Resources");
        let mut design: serde_json::Value = serde_json::from_str(&std::fs::read_to_string(res.join("Aeolia/aeolia.json")).unwrap()).unwrap();
        let road = serde_json::from_str(&std::fs::read_to_string(repo().join("ride-engine/tests/tunnels/ridgeway.json")).unwrap()).unwrap();
        design["roads"].as_array_mut().unwrap().push(road);
        let mut names: Vec<_> = std::fs::read_dir(res.join("Climbs")).unwrap().map(|e| e.unwrap().path()).collect();
        names.sort();
        let climbs: Vec<Vec<u8>> = names.iter().map(|p| std::fs::read(p).unwrap()).collect();
        World::from_design(&design.to_string(), &climbs).unwrap()
    })
}

fn key0(x: f64, y: f64) -> TileKey {
    TileKey::new(0, (x / 256.0).floor() as i64, (y / 256.0).floor() as i64)
}

/// The near tiles the bore runs through.
fn bore_tiles(w: &World) -> BTreeSet<TileKey> {
    meshes::tunnels::bores(w)[0].line.iter().map(|p| key0(p.0, p.1)).collect()
}

/// The ground's cover of a tile seen from above, square metres.
fn covered(key: TileKey, w: &World) -> f64 {
    let m = tiles::terrain(key, w);
    m.indices
        .chunks(3)
        .map(|t| {
            let [a, b, c] = [t[0], t[1], t[2]].map(|i| m.positions[i as usize]);
            (((b.x - a.x) * (c.z - a.z) - (c.x - a.x) * (b.z - a.z)) as f64).abs() / 2.0
        })
        // Skirts hang straight down and cover nothing.
        .sum()
}

fn placed(w: &World) -> Vec<SceneryInstance> {
    bore_tiles(w).into_iter().flat_map(|k| tiles::scenery(k, w).instances).collect()
}

#[test]
fn the_ground_is_holed_only_at_the_portals() {
    let w = world();
    let b = &meshes::tunnels::bores(w)[0];
    let (start, end) = (b.tunnel.start_m, b.tunnel.end_m);
    let point = |m: f64| b.line.iter().min_by(|p, q| (p.3 - m).abs().total_cmp(&(q.3 - m).abs())).unwrap();
    let full = 256.0 * 256.0;
    for m in [start + 5.0, end - 5.0] {
        let p = point(m);
        // The mouth may straddle tiles: the holes of the tiles round it.
        let k = key0(p.0, p.1);
        let hole: f64 = (-1..=1).flat_map(|dx| (-1..=1).map(move |dy| TileKey::new(0, k.x + dx, k.y + dy))).map(|t| full - covered(t, w)).sum();
        assert!(hole > 10.0 && hole < 1500.0, "the hole at {m} m is {hole:.0} m²");
    }
    let middle = point((start + end) / 2.0);
    let key = key0(middle.0, middle.1);
    assert!((full - covered(key, w)).abs() < 1.0, "the hill over the middle is holed");
    // Nothing of the hill is left standing in the opening.
    let m = tiles::terrain(key0(point(start + 5.0).0, point(start + 5.0).1), w);
    for t in m.indices.chunks(3) {
        let [a, c, d] = [t[0], t[1], t[2]].map(|i| m.positions[i as usize]);
        let (x, y) = (((a.x + c.x + d.x) / 3.0) as f64, -((a.z + c.z + d.z) / 3.0) as f64);
        let Some(hit) = b.at(x, y, b.clear_half_m - 0.5) else { continue };
        let depth = b.depth(hit.along_m);
        if depth > 0.0 && depth < 15.0 {
            let (low, high) = (a.y.min(c.y).min(d.y) as f64 - hit.elevation_m, a.y.max(c.y).max(d.y) as f64 - hit.elevation_m);
            assert!(low >= 6.5 || high <= 0.3, "ground from {low:.1} to {high:.1} m over the road stands in the bore {depth:.1} m in");
        }
    }
}

#[test]
fn a_tunnel_is_lined_lit_and_framed_by_its_portals() {
    let w = world();
    let b = &meshes::tunnels::bores(w)[0];
    let all = placed(w);
    let portals: Vec<_> = all.iter().filter(|i| i.kind == K::TunnelPortal && i.variant == 0).collect();
    assert_eq!(portals.len(), 2);
    // Over each rock face its crown, stretched from the bench to the face's top as the hill there has it.
    let crowns: Vec<_> = all.iter().filter(|i| i.kind == K::TunnelPortal && i.variant == 2).collect();
    assert_eq!(crowns.len(), 2);
    let tops = [w.map.portal_face_top(b.road, &b.tunnel, true), w.map.portal_face_top(b.road, &b.tunnel, false)];
    for c in &crowns {
        let o = c.transform.cols[3];
        let face = portals.iter().map(|p| p.transform.cols[3]).min_by(|a, q| {
            let d = |v: &meshes::simd::V4| (v.x - o.x).hypot(v.z - o.z);
            d(a).total_cmp(&d(q))
        });
        let reach = (o.y - face.unwrap().y + c.transform.cols[1].y * meshes::place::tunnels::CROWN_MODEL_M as f32) as f64;
        assert!(tops.iter().any(|t| (reach - t).abs() < 0.05), "a crown reaching {reach:.1} m for faces {tops:?}");
    }
    for p in &portals {
        // Each faces out of the hill: its +x (into the bore) points at the tunnel's middle.
        let o = p.transform.cols[3];
        let (x, y) = (o.x as f64, -(o.z as f64));
        let into = p.transform.cols[0];
        let mid = b.line[b.line.len() / 2];
        let near = b.line.iter().min_by(|a, q| (a.0 - x).hypot(a.1 - y).total_cmp(&(q.0 - x).hypot(q.1 - y))).unwrap();
        let ahead = b.line.iter().find(|q| (q.3 - near.3).abs() > 8.0 && (q.3 - near.3).signum() == (mid.3 - near.3).signum()).unwrap();
        let along = (ahead.0 - near.0, ahead.1 - near.1);
        assert!(into.x as f64 * along.0 - into.z as f64 * along.1 > 0.0, "a portal faces into the hill");
    }
    let lining: Vec<_> = all.iter().filter(|i| i.kind == K::TunnelLining).collect();
    let expected = (b.tunnel.length_m() / 2.5).ceil() as usize;
    assert!(lining.len().abs_diff(expected) <= 2, "{} lining pieces for {expected}", lining.len());
    // A modern bore's lining, an SOS niche every 150 m.
    assert!(lining.iter().all(|i| i.variant == 0 || i.variant == 2));
    let niches = lining.iter().filter(|i| i.variant == 2).count();
    let spacing = meshes::place::tunnels::SOS_SPACING_M;
    assert!(niches.abs_diff((b.tunnel.length_m() / spacing) as usize) <= 1, "{niches} SOS niches");
    let lamps: Vec<f64> = meshes::place::tunnels::lamps(b.tunnel.start_m, b.tunnel.end_m);
    assert_eq!(all.iter().filter(|i| i.kind == K::TunnelLamp).count(), lamps.len() * 2);
    assert!((lamps[1] - lamps[0] - 6.0).abs() < 1e-6 && lamps.windows(2).any(|w| (w[1] - w[0] - 12.0).abs() < 1e-6));
}

#[test]
fn an_old_bore_is_lined_at_its_ends_with_refuges_and_bare_rock_between() {
    use meshes::place::tunnels::lining_variant;
    let b = &meshes::tunnels::bores(world())[0];
    let mut t = b.tunnel.clone();
    t.style = world::tunnel::TunnelStyle::Masonry;
    let (s, e) = (t.start_m, t.end_m);
    assert_eq!(lining_variant(&t, s + 10.0, s + 12.5), 1);
    assert_eq!(lining_variant(&t, e - 12.5, e - 10.0), 1);
    assert_eq!(lining_variant(&t, s + 101.0, s + 103.5), 4);
    assert_eq!(lining_variant(&t, s + 99.0, s + 101.5), 3);
    t.style = world::tunnel::TunnelStyle::Rock;
    assert_eq!(lining_variant(&t, s + 149.0, s + 151.5), 2);
    assert_eq!(lining_variant(&t, s + 101.0, s + 103.5), 0);
}

#[test]
fn no_roadside_scenery_stands_in_a_tunnel() {
    let w = world();
    let inside: Vec<_> = placed(w)
        .into_iter()
        .filter(|i| !matches!(i.kind, K::TunnelPortal | K::TunnelLining | K::TunnelLamp))
        .filter(|i| {
            let o = i.transform.cols[3];
            meshes::tunnels::inside(w, o.x as f64, -(o.z as f64), o.y as f64)
        })
        .map(|i| i.kind)
        .collect();
    assert!(inside.is_empty(), "{inside:?} in the tunnel");
}

#[test]
fn the_minimap_has_a_line_for_each_tunnel() {
    let w = world();
    let f = minimap::features(w);
    let lines = f["tunnels"].as_array().unwrap();
    assert_eq!(lines.len(), 1);
    let p: Vec<f64> = lines[0].as_array().unwrap().iter().map(|v| v.as_f64().unwrap()).collect();
    let length: f64 = p.chunks(2).collect::<Vec<_>>().windows(2).map(|w| (w[1][0] - w[0][0]).hypot(w[1][1] - w[0][1])).sum();
    assert!((length - 1600.0).abs() < 40.0, "the line is {length:.0} m");
    // The shipped design has none, and no key for them.
    assert!(minimap::features(common::world()).get("tunnels").is_none());
}
