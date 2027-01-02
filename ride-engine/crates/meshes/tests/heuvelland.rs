//! Heuvelland (spec `aeolia-world-design.md`): walls that climb the ground as it lies, the routes that ride them, sunken
//! lanes between banks under beeches, and hoogstam orchards.

mod common;

use common::*;
use meshes::scenery::SceneryKind as K;
use meshes::TileKey;
use world::landmarks::LandmarkKind;

const WALLS: [&str; 6] = ["cobblers-wall", "kalkberg", "dassenberg", "bergrade-wall", "keienberg", "mergelweg"];
const APPLE: u8 = meshes::place::heuvelland::HOOGSTAM_APPLE as u8;
const PEAR: u8 = meshes::place::heuvelland::HOOGSTAM_PEAR as u8;
const BEECH: u8 = meshes::place::heuvelland::CANOPY_BEECH as u8;

fn tiles_round(x: f64, y: f64, reach: f64) -> Vec<TileKey> {
    let (lo, hi) = (key0(x - reach, y - reach), key0(x + reach, y + reach));
    (lo.y..=hi.y).flat_map(|j| (lo.x..=hi.x).map(move |i| TileKey::new(0, i, j))).collect()
}

#[test]
fn the_walls_climb_the_ground_as_it_lies() {
    let map = &world().map;
    for id in WALLS {
        let s = map.segments.iter().find(|s| s.id == id).unwrap_or_else(|| panic!("no segment {id}"));
        let road = &map.roads[s.road];
        let (lo, hi) = (s.start_m.min(s.end_m), s.start_m.max(s.end_m));
        let len = hi - lo;
        let gain = (road.elevation(s.end_m) - road.elevation(s.start_m)).abs();
        assert!(gain >= 80.0 && gain / len >= 0.05, "{id}: {gain:.0} m in {len:.0} m");
        let mut steepest: f64 = 0.0;
        let mut m = lo;
        while m + 50.0 <= hi {
            steepest = steepest.max((road.elevation(m + 50.0) - road.elevation(m)).abs() / 50.0);
            let p = road.samples[(m / 10.0) as usize];
            let below = map.land().height(p.x, p.y) - p.elevation_m;
            assert!(below.abs() <= 9.0, "{id} at {m:.0} m: {below:.1} m off the ground");
            m += 10.0;
        }
        assert!(steepest <= 0.22, "{id}: {:.1}%", steepest * 100.0);
        if id == "kalkberg" {
            assert!(steepest > 0.18, "the Kalkberg's kick is {:.1}%", steepest * 100.0);
        }
    }
}

#[test]
fn the_kalkberg_is_the_steepest_road() {
    let map = &world().map;
    // The classic climbs off the coast keep their real, steeper ramps.
    let climbs: Vec<String> = map.islands.iter().flat_map(|i| [i.foot_junction(), i.top_junction()]).collect();
    let steepest = |r: &world::road::Road| {
        r.samples.windows(2).map(|w| (w[1].elevation_m - w[0].elevation_m).abs() / 10.0).fold(0.0, f64::max)
    };
    let (name, grade) = map.roads.iter().filter(|r| !climbs.contains(&r.to)).map(|r| (r.name.as_str(), steepest(r)))
        .max_by(|a, b| a.1.total_cmp(&b.1)).unwrap();
    assert_eq!(name, "Kalkberg", "{name} at {:.1}%", grade * 100.0);
    assert!(grade > 0.18);
    let chapel = road("Chapel Wall");
    assert!(steepest(chapel) > 0.11);
    assert_eq!(chapel.surface_at(chapel.length_m() - 50.0), world::surface::RoadSurface::Cobbles);
}

#[test]
fn the_plateau_lanes_are_concrete_slabs() {
    use world::surface::RoadSurface::Concrete;
    for name in ["Plateauweg", "Mergelweg"] {
        let slabs: f64 = road(name).surfaces.iter().filter(|s| s.surface == Concrete).map(|s| s.end_m - s.start_m).sum();
        assert!(slabs > 500.0, "{name} has {slabs:.0} m of slabs");
    }
}

#[test]
fn the_routes_ride_every_wall_up() {
    let (short, classic) = (route("bergrade-loop"), route("heuvelland-classic"));
    assert!((10_000.0..16_000.0).contains(&short.length_m()), "the Bergrade Loop is {:.0} m", short.length_m());
    assert!((40_000.0..55_000.0).contains(&classic.length_m()), "the Heuvelland Classic is {:.0} m", classic.length_m());
    assert!(classic.gain_m() > 600.0, "the Heuvelland Classic climbs {:.0} m", classic.gain_m());
    for id in WALLS {
        let ridden = [&short, &classic].iter().any(|r| r.segments.iter().any(|s| s.segment.id == id));
        assert!(ridden, "no Heuvelland route rides {id} up");
    }
}

#[test]
fn a_sunken_lane_runs_between_banks() {
    let map = &world().map;
    let road = road("Dassenberg");
    let stretch = road.surfaces.iter().find(|s| s.sunken).expect("the Dassenberg is sunken");
    let mut rises = vec![];
    let mut m = stretch.start_m + 60.0;
    while m < stretch.end_m - 60.0 {
        let (a, b) = (road.samples[(m / 10.0) as usize], road.samples[(m / 10.0) as usize + 1]);
        let (dx, dy) = (b.x - a.x, b.y - a.y);
        let n = dx.hypot(dy);
        let (rx, ry) = (dy / n, -dx / n);
        for side in [-1.0, 1.0] {
            let off = road.half_width + 6.5;
            let rise = map.height(a.x + rx * off * side, a.y + ry * off * side) - a.elevation_m;
            assert!((2.5..5.3).contains(&rise), "a bank {rise:.1} m high at {m:.0} m");
            rises.push(rise);
        }
        m += 40.0;
    }
    let mean = rises.iter().sum::<f64>() / rises.len() as f64;
    assert!(rises.len() > 40 && mean >= 3.5, "banks average {mean:.1} m over {} sides", rises.len());
}

#[test]
fn beeches_arch_over_a_sunken_lane() {
    let road = road("Dassenberg");
    let stretch = road.surfaces.iter().find(|s| s.sunken).unwrap();
    let mid = road.samples[((stretch.start_m + stretch.end_m) / 20.0) as usize];
    let beeches: Vec<_> = scatter_all(tiles_round(mid.x, mid.y, 300.0))
        .into_iter()
        .filter(|i| i.kind == K::Broadleaf && i.variant == BEECH)
        .filter(|i| {
            let (x, y) = at(i);
            world().map.nearest_road(x, y).is_some_and(|h| h.road == road.id && h.sunken && h.distance_m < road.half_width + 9.0)
        })
        .collect();
    assert!(beeches.len() >= 30, "{} beeches along the Dassenberg's sunken stretch", beeches.len());
    // Each leans its long limbs (local +x) out over the lane.
    let over = beeches
        .iter()
        .filter(|i| {
            let (x, y) = at(i);
            let s = road.samples.iter().min_by(|a, b| (a.x - x).hypot(a.y - y).total_cmp(&(b.x - x).hypot(b.y - y))).unwrap();
            let limb = (i.transform.cols[0].x as f64, -i.transform.cols[0].z as f64);
            (s.x - x) * limb.0 + (s.y - y) * limb.1 > 0.0
        })
        .count();
    assert!(over * 10 >= beeches.len() * 9, "{over} of {} lean over the lane", beeches.len());
}

#[test]
fn an_orchard_is_rows_of_hoogstam() {
    let marks = world().landmarks();
    let orchards: Vec<_> = marks.iter().filter(|m| m.kind == LandmarkKind::Orchard).collect();
    assert!(orchards.len() >= 5, "{} orchards", orchards.len());
    let map = &world().map;
    for o in orchards {
        let trees: Vec<_> = scatter_all(tiles_round(o.x, o.y, 80.0))
            .into_iter()
            .filter(|i| i.kind == K::Broadleaf && (i.variant == APPLE || i.variant == PEAR))
            .filter(|i| {
                let (x, y) = at(i);
                (x - o.x).hypot(y - o.y) < 60.0
            })
            .collect();
        assert!(trees.len() >= 12, "{}: {} trees", o.name, trees.len());
        let pears = trees.iter().filter(|i| i.variant == PEAR).count();
        assert!(pears * 20 <= trees.len() * 8, "{}: {pears} of {} pears", o.name, trees.len());
        for t in &trees {
            let (x, y) = at(t);
            assert!(map.land().water_level(x, y).is_none(), "{}: a tree in water", o.name);
            let hit = map.nearest_road(x, y);
            assert!(hit.is_none_or(|h| h.distance_m > h.half_width + 3.0), "{}: a tree beside a road", o.name);
        }
        // In rows: most trees have a neighbour 8–13 m off.
        let spaced = trees.iter().filter(|a| {
            let (ax, ay) = at(a);
            trees.iter().any(|b| {
                let (bx, by) = at(b);
                (8.0..13.0).contains(&(ax - bx).hypot(ay - by))
            })
        });
        assert!(spaced.count() * 10 >= trees.len() * 7, "{}: not in rows", o.name);
    }
}

#[test]
fn heuvelland_is_open_farmland_with_woods_on_its_steep_sides() {
    use meshes::place::scenery::woods;
    let w = world();
    let (mut n, mut wooded, mut steep, mut steep_wooded) = (0, 0, 0, 0);
    for j in 0..160 {
        for i in 0..100 {
            let (x, y) = (-6400.0 + i as f64 * 48.0, -5000.0 + j as f64 * 52.0);
            if w.map.land().biome(world::design::Biome::Fields, x, y) <= 0.5 || w.map.land().height(x, y) < 20.0 {
                continue;
            }
            let h = w.map.land().height(x, y);
            let fall = ((w.map.land().height(x + 10.0, y) - h).hypot(w.map.land().height(x, y + 10.0) - h)) / 10.0;
            let v = woods(x, y, w) >= 0.6;
            n += 1;
            wooded += v as usize;
            if fall > 0.3 {
                steep += 1;
                steep_wooded += v as usize;
            }
        }
    }
    assert!(n > 2000, "{n} cells");
    assert!(wooded * 4 < n, "{wooded} of {n} cells wooded: it reads as forest");
    assert!(steep_wooded * 2 > steep, "{steep_wooded} of {steep} steep cells wooded");
}

#[test]
fn a_sunken_lanes_banks_are_drawn_finer_than_the_ground() {
    let road = road("Dassenberg");
    let stretch = road.surfaces.iter().find(|s| s.sunken).unwrap();
    let mid = road.samples[((stretch.start_m + stretch.end_m) / 20.0) as usize];
    let key = key0(mid.x, mid.y);
    let mesh = meshes::tiles::terrain(key, world());
    let n = meshes::tiles::CELLS[0] + 1;
    let extra = &mesh.positions[n * n + 4 * n..];
    // The sunk copies of the grid's vertices under the faces, then the skin: a vertex every metre and half metre.
    let skin: Vec<_> = extra.iter().filter(|p| (world().map.height(p.x as f64, -p.z as f64) + 0.02 - p.y as f64).abs() < 0.05).collect();
    assert!(skin.len() > 2 * 28 * 150, "{} skin vertices", skin.len());
    assert!(extra.len() > skin.len(), "the grid's faces sink under the skin");
}

#[test]
fn a_marl_cave_is_cut_into_its_hill() {
    let m = &world().map;
    assert_eq!(m.cuttings.len(), 2, "Mergelgrot and Kalkgrot");
    for c in &m.cuttings {
        let at = |back: f64, out: f64| m.height(c.x - c.facing.0 * back + c.facing.1 * out, c.y - c.facing.1 * back - c.facing.0 * out) - c.floor;
        assert!(at(-4.0, 0.0).abs() < 0.3, "a level floor before the face: {:.1}", at(-4.0, 0.0));
        assert!(at(5.0, 0.0) > 6.5, "the face's top behind it: {:.1}", at(5.0, 0.0));
        assert!(at(18.0, 0.0) > at(5.0, 0.0) + 2.0, "the hill rising on behind");
        for out in [-10.0, 10.0] {
            assert!(at(0.0, out) > 3.0, "a flank past the face's end: {:.1}", at(0.0, out));
        }
        // Facing its road: the road lies ahead of the mouth.
        let road = m.nearest_road(c.x, c.y).unwrap();
        let ahead = m.nearest_road(c.x + c.facing.0 * 10.0, c.y + c.facing.1 * 10.0).unwrap();
        assert!(ahead.distance_m < road.distance_m, "the mouth faces its road");
    }
}
