//! The road's pieces (spec `island-level.md`, Pieces): junctions joined by patches with rounded kerbs and no ribbon
//! (so no edge line) across their mouths, road changes tapering over 8 to 15 m with no step in width or kerb.

mod common;

use common::*;
use meshes::mesh::WorldMesh;
use meshes::pieces::junction::{inside, Built};
use meshes::pieces::{self, change, junction, junction_mesh, ChangeKind, JunctionKind, RoadPieces};
use meshes::road_mesh;
use meshes::tiles;

fn distance_to_outline(outline: &[(f64, f64)], p: (f64, f64)) -> f64 {
    let n = outline.len();
    (0..n)
        .map(|i| {
            let (a, b) = (outline[i], outline[(i + 1) % n]);
            let (dx, dy) = (b.0 - a.0, b.1 - a.1);
            let t = (((p.0 - a.0) * dx + (p.1 - a.1) * dy) / (dx * dx + dy * dy).max(1e-12)).clamp(0.0, 1.0);
            (a.0 + dx * t - p.0).hypot(a.1 + dy * t - p.1)
        })
        .fold(f64::INFINITY, f64::min)
}

fn built() -> Vec<Built> {
    pieces::built(world()).to_vec()
}

#[test]
fn every_junction_type_is_picked_somewhere_and_can_be_named() {
    let w = world();
    let kinds: std::collections::BTreeSet<String> = pieces::junctions(w).iter().map(|p| format!("{:?}", p.kind)).collect();
    for k in ["T", "Crossroads", "YFork", "ShallowMerge", "MiniRoundabout", "TownSquare"] {
        assert!(kinds.contains(k), "no {k} picked: {kinds:?}");
    }
    let named = junction::pick(w, "dyke-gate", Some(JunctionKind::MiniRoundabout)).unwrap();
    assert_eq!(named.kind, JunctionKind::MiniRoundabout);
    assert!(named.main.is_empty(), "every arm of a roundabout gives way");
    let text = serde_json::to_string(&pieces::pieces(w)).unwrap();
    assert_eq!(serde_json::from_str::<RoadPieces>(&text).unwrap(), pieces::pieces(w));
}

/// No ribbon reaches into a junction's carriageway, so no edge line crosses its mouths; only the patch and its paint do.
#[test]
fn no_ribbon_or_edge_line_inside_a_junction() {
    let w = world();
    let mut checked = 0;
    for b in built() {
        let key = key0(b.centre.0, b.centre.1);
        let mut mesh = WorldMesh::default();
        for dx in -1..=1 {
            for dy in -1..=1 {
                mesh.append(&tiles::roads(meshes::TileKey::new(0, key.x + dx, key.y + dy), w), &meshes::simd::M4::IDENTITY);
            }
        }
        for (p, uv) in mesh.positions.iter().zip(&mesh.uvs) {
            let surface = ((uv.x + 10.0) / 20.0).floor();
            let (kind, class) = (surface.rem_euclid(8.0) as i32, (surface / 8.0).floor() as usize);
            let across = (uv.x - 20.0 * surface).abs() as f64;
            let q = (p.x as f64, -p.z as f64);
            // Lines are painted on the carriageway; verges of arms leaving close together may overlap.
            let carriageway = if class == 7 { world::road::RoadClass::Main } else { world::road::RoadClass::ALL[class.min(6)] }.half_width();
            if kind >= 6 || across > carriageway || !inside(&b.outline, q.0, q.1) {
                continue;
            }
            checked += 1;
            let d = distance_to_outline(&b.outline, q);
            assert!(d < 0.02, "{}: a ribbon vertex {d:.2} m inside its piece at ({:.1}, {:.1}) u {}", b.piece.junction, q.0 - b.centre.0, q.1 - b.centre.1, uv.x);
        }
    }
    assert!(checked > 0);
}

/// Each kerb corner runs from one mouth's edge to the next without a gap or a kink.
#[test]
fn kerb_corners_are_continuous() {
    for b in built() {
        for c in &b.corners {
            let (a, z) = (&b.arms[c.a], &b.arms[c.b]);
            let (first, last) = (c.path[0], *c.path.last().unwrap());
            assert!((first.0 - a.left.0).hypot(first.1 - a.left.1) < 1e-3, "{}: corner leaves its mouth", b.piece.junction);
            assert!((last.0 - z.right.0).hypot(last.1 - z.right.1) < 1e-3, "{}: corner misses its mouth", b.piece.junction);
            for k in 1..c.path.len() - 1 {
                let (p, q, r) = (c.path[k - 1], c.path[k], c.path[k + 1]);
                let (h1, h2) = ((q.1 - p.1).atan2(q.0 - p.0), (r.1 - q.1).atan2(r.0 - q.0));
                let turn = (h2 - h1 + std::f64::consts::PI).rem_euclid(std::f64::consts::TAU) - std::f64::consts::PI;
                assert!(turn.abs().to_degrees() < 35.0, "{}: corner {}->{} kinks {:.0}° at {k} of {:?}", b.piece.junction, c.a, c.b, turn.to_degrees(), c.path);
                let arc = c.on_arc[k - 1] && c.on_arc[k];
                assert!(!arc || (q.0 - p.0).hypot(q.1 - p.1) < 2.0, "{}: a corner's arc has a gap", b.piece.junction);
            }
        }
    }
}

/// Every arm's ribbon ends on vertices of its piece, within a centimetre, at level 0 and the farther tiles.
#[test]
fn ribbon_ends_meet_the_piece() {
    let w = world();
    let changes = change::by_road(w);
    for lift in [tiles::road_lift(meshes::TileKey::new(0, 0, 0)), tiles::road_lift(meshes::TileKey::new(1, 0, 0))] {
        for b in built() {
            let mut patch = WorldMesh::default();
            junction_mesh::patch(&b, w, lift, true, &mut patch);
            for a in &b.arms {
                let road = &w.map.roads[a.arm.road];
                let row = road_mesh::row(road, a.along, lift, &changes[road.id], None);
                for p in &row.positions {
                    let near = patch
                        .positions
                        .iter()
                        .map(|q| (*q - *p).to_array().iter().map(|v| v * v).sum::<f32>().sqrt())
                        .fold(f32::MAX, f32::min);
                    assert!(near < 0.01, "{}: ribbon end {near} m from its piece", b.piece.junction);
                }
            }
        }
    }
}

/// A road change's cross-section moves smoothly from one look to the other: no step in width, kerb or deck.
#[test]
fn road_changes_taper_without_a_step() {
    let w = world();
    let all = pieces::changes(w);
    assert!(all.iter().any(|c| c.kind == ChangeKind::TownGateway) && all.iter().any(|c| c.kind == ChangeKind::Feathered));
    let mut long_enough = 0;
    for c in all.iter() {
        let road = &w.map.roads[c.road];
        let on = &change::by_road(w)[c.road];
        let length = c.end_m - c.start_m;
        assert!(length <= 15.0 + 1e-9, "a {:?} {length} m long", c.kind);
        long_enough += usize::from(length >= 8.0 - 1e-9);
        let mut previous: Option<Vec<change::Col>> = None;
        let mut m = c.start_m - 1.0;
        while m <= c.end_m + 1.0 {
            let (_, cols) = change::section(road, m, on);
            if let Some(prev) = &previous {
                for (a, b) in prev.iter().zip(&cols) {
                    let (step, rise) = ((a.offset - b.offset).abs(), (a.depth - b.depth).abs());
                    assert!(step < 0.12, "{:?} on {}: a column jumps {step:.2} m at {m:.1}", c.kind, road.name);
                    assert!(rise < 0.03, "{:?} on {}: a step of {rise:.2} m at {m:.1}", c.kind, road.name);
                }
            }
            previous = Some(cols);
            m += 0.1;
        }
    }
    assert!(long_enough * 10 >= all.len() * 9, "{long_enough} of {} changes 8 m or longer", all.len());
}



/// Riders through a junction keep to its piece: wherever a route's line runs over a piece, the room either side of it
/// ends on the tarmac as drawn (the piece's carriageway or an arm's ribbon), on every one of Aeolia's routes.
#[test]
fn riders_through_a_junction_stay_on_its_piece() {
    let w = world();
    let outlines: Vec<Vec<(f64, f64)>> = meshes::pieces::built(w).iter().map(|b| b.outline.clone()).collect();
    let (mut checked, mut off) = (0, vec![]);
    for e in w.route_entries().iter().filter(|e| e.style != world::route::RouteStyle::Classic) {
        let route = w.route(&e.id).unwrap_or_else(|| panic!("{} doesn't build", e.id));
        let paved = w.paved(&route);
        let mut d = 0.0;
        while d < route.length_m() {
            let here = route.position(d);
            let on_piece = outlines.iter().any(|o| meshes::pieces::junction::inside(o, here.x, here.y));
            if let (true, Some((left, right))) = (on_piece, route.room(d)) {
                let (nx, ny) = (here.heading.sin(), -here.heading.cos());
                for (side, s) in [(1.0, right), (-1.0, left)] {
                    let (x, y) = (here.x + nx * s * side, here.y + ny * s * side);
                    checked += 1;
                    if paved.beyond(x, y) > 0.01 {
                        off.push(format!("{} at {d:.0} m: {x:.1}, {y:.1} is {:.2} m off the tarmac", e.id, paved.beyond(x, y)));
                    }
                }
            }
            d += world::route::Route::ROOM_SPACING;
        }
    }
    assert!(checked > 200, "only {checked} points through junctions");
    assert!(off.is_empty(), "{} of {checked} off the tarmac: {:?}", off.len(), &off[..off.len().min(10)]);
}

/// A mini roundabout's island is a painted ring round bare asphalt, not a disc of paint riders cross.
#[test]
fn a_mini_roundabouts_island_is_a_ring_round_asphalt() {
    use meshes::pieces::markings::{ISLAND_BAND, ISLAND_M};
    let w = world();
    let mut checked = 0;
    for b in built().iter().filter(|b| b.piece.kind == JunctionKind::MiniRoundabout) {
        let mesh = tiles::roads(key0(b.centre.0, b.centre.1), w);
        let paint = junction_mesh::paint_u();
        let (mut in_middle, mut on_ring) = (0, 0);
        for t in mesh.indices.chunks(3) {
            if t.iter().any(|&i| (mesh.uvs[i as usize].x - paint).abs() > 1e-3) {
                continue;
            }
            let pts: Vec<(f64, f64)> = t.iter().map(|&i| (mesh.positions[i as usize].x as f64 - b.centre.0, -mesh.positions[i as usize].z as f64 - b.centre.1)).collect();
            let r = |p: (f64, f64)| p.0.hypot(p.1);
            if pts.iter().any(|&p| r(p) < ISLAND_M - ISLAND_BAND - 0.05) {
                in_middle += 1;
            }
            if pts.iter().all(|&p| (r(p) - (ISLAND_M - ISLAND_BAND / 2.0)).abs() <= ISLAND_BAND / 2.0 + 0.01) {
                on_ring += 1;
            }
        }
        assert_eq!(in_middle, 0, "{}: paint inside the island's ring", b.piece.junction);
        assert!(on_ring >= 40, "{}: the island's ring has {on_ring} triangles", b.piece.junction);
        checked += 1;
    }
    assert!(checked > 0);
}

/// A dyke's red strips run on through its junctions: round each corner between two dykes, and along a dyke main road
/// across its side roads' mouths. They stop at a roundabout's give-way line, as Dutch strips do, and squares are paved.
#[test]
fn dyke_strips_run_through_their_junctions() {
    use meshes::pieces::markings::{main_path, RED_V};
    use world::road::RoadClass;
    let w = world();
    let dyke = |b: &Built, k: usize| w.map.roads[b.arms[k].arm.road].road_class == RoadClass::Dyke;
    let mut checked = 0;
    let through = |b: &Built| !matches!(b.piece.kind, JunctionKind::MiniRoundabout | JunctionKind::TownSquare);
    for b in built().iter().filter(|b| through(b) && (0..b.arms.len()).filter(|&k| dyke(b, k)).count() >= 2) {
        let mut mesh = WorldMesh::default();
        let key = key0(b.centre.0, b.centre.1);
        for dx in -1..=1 {
            for dy in -1..=1 {
                mesh.append(&tiles::roads(meshes::TileKey::new(0, key.x + dx, key.y + dy), w), &meshes::simd::M4::IDENTITY);
            }
        }
        let paint = junction_mesh::paint_u();
        let red: Vec<[(f64, f64); 3]> = mesh
            .indices
            .chunks(3)
            .filter(|t| t.iter().all(|&i| (mesh.uvs[i as usize].x - paint).abs() < 1e-3 && mesh.uvs[i as usize].y >= RED_V))
            .map(|t| [0, 1, 2].map(|k| (mesh.positions[t[k] as usize].x as f64, -mesh.positions[t[k] as usize].z as f64)))
            .collect();
        let covered = |p: (f64, f64)| {
            red.iter().any(|t| {
                let c = |a: (f64, f64), b: (f64, f64)| (b.0 - a.0) * (p.1 - a.1) - (b.1 - a.1) * (p.0 - a.0);
                let (d0, d1, d2) = (c(t[0], t[1]), c(t[1], t[2]), c(t[2], t[0]));
                (d0 >= 0.0 && d1 >= 0.0 && d2 >= 0.0) || (d0 <= 0.0 && d1 <= 0.0 && d2 <= 0.0)
            })
        };
        println!("dyke junction {} at ({:.0}, {:.0}): {} red triangles", b.piece.junction, b.centre.0, b.centre.1, red.len());
        assert!(!red.is_empty(), "{}: no red strips through it", b.piece.junction);
        if let Some((_, _, path)) = main_path(b).filter(|(ia, ib, _)| dyke(b, *ia) && dyke(b, *ib)) {
            let mid = path.len() / 2;
            let (p, q) = (path[mid - 1], path[mid + 1]);
            let l = (q.0 - p.0).hypot(q.1 - p.1);
            let n = (-(q.1 - p.1) / l, (q.0 - p.0) / l);
            for side in [-1.0, 1.0] {
                let at = (path[mid].0 + n.0 * 2.2 * side, path[mid].1 + n.1 * 2.2 * side);
                assert!(covered(at), "{}: the main road's red strip stops in the junction", b.piece.junction);
            }
        }
        checked += 1;
    }
    assert!(checked > 0);
}

/// A brick junction's kerbed brick streets are each edged at its mouth by a band of grey setts across the street.
#[test]
fn brick_junctions_edge_their_mouths_with_setts() {
    use meshes::pieces::markings::GUTTER_V;
    use world::road::RoadClass;
    use world::surface::RoadSurface;
    let w = world();
    let mut checked = 0;
    for b in built().iter().filter(|b| b.piece.surface == RoadSurface::Bricks) {
        let mut mesh = WorldMesh::default();
        let key = key0(b.centre.0, b.centre.1);
        for dx in -1..=1 {
            for dy in -1..=1 {
                mesh.append(&tiles::roads(meshes::TileKey::new(0, key.x + dx, key.y + dy), w), &meshes::simd::M4::IDENTITY);
            }
        }
        let paint = junction_mesh::paint_u();
        let setts: Vec<(f64, f64)> = mesh
            .positions
            .iter()
            .zip(&mesh.uvs)
            .filter(|(_, uv)| (uv.x - paint).abs() < 0.5 && uv.y >= GUTTER_V)
            .map(|(p, _)| (p.x as f64, -p.z as f64))
            .collect();
        for a in &b.arms {
            let road = &w.map.roads[a.arm.road];
            let look = change::look(road, a.along);
            if look.0 != RoadSurface::Bricks || !matches!(look.1, RoadClass::Boulevard | RoadClass::Main | RoadClass::Country | RoadClass::Polder) {
                continue;
            }
            let near = setts.iter().filter(|p| (p.0 - a.mouth.0).hypot(p.1 - a.mouth.1) < a.edge.0.max(a.edge.1) + 1.0).count();
            assert!(near >= 4, "{}: no setts across road {}'s mouth", b.piece.junction, road.id);
            checked += 1;
        }
    }
    assert!(checked > 0);
}
