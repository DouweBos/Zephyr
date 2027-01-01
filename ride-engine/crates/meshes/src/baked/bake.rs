//! Baking a world into a level: the generator runs once more and what it gives each tile is written down, so tiles
//! built from the level match those built from the design byte for byte.

use super::encode::{self, kind_name};
use crate::scenery::{SceneryInstance, SceneryKind};
use crate::simd::M4;
use crate::tiles::{self, TileKey};
use crate::World;
use level::dir::instances_path;
use level::{CoverTile, Instance, LevelDir, Manifest, TerrainTile, TileClass, N, TILE_M};
use std::collections::{BTreeMap, HashMap, HashSet};

#[cfg(not(target_arch = "wasm32"))]
use rayon::prelude::*;

/// What a bake wrote.
#[derive(Debug, Default)]
pub struct Report {
    pub level_tiles: usize,
    pub sea_tiles: usize,
    pub generated_tiles: usize,
    pub instances: usize,
    /// Instances whose transform needed its full basis.
    pub with_basis: usize,
    /// Placements standing farther from the tile that placed them than the loader looks.
    pub strays: usize,
}

/// One placement before it's written: what, where, which levels draw it and the tile that placed it.
#[derive(Clone)]
struct Placement {
    kind: SceneryKind,
    variant: u8,
    transform: M4,
    mid_height: Option<f32>,
    levels: Vec<u8>,
    tile: [i64; 3],
}

impl Placement {
    fn file(&self) -> (i64, i64) {
        let o = self.transform.cols[3];
        level::tile_of(o.x as f64, -o.z as f64)
    }

    fn instance(&self) -> (Instance, bool) {
        let pose = encode::pose(&self.transform);
        let lowest = self.levels.iter().copied().min().unwrap_or(0);
        let [x, y, n] = self.tile;
        let with_basis = pose.basis.is_some();
        let mut i = Instance::hand(format!("b{lowest}.{x}.{y}.{n}"), kind_name(self.kind), self.variant, pose.at, pose.yaw, pose.scale);
        i.basis = pose.basis;
        i.levels = self.levels.clone();
        i.mid_height = self.mid_height;
        i.source = level::Source::Bake.name();
        i.tile = Some(self.tile);
        (i, with_basis)
    }
}

fn same_but_height(a: &SceneryInstance, b: &SceneryInstance) -> bool {
    let (p, q) = (&a.transform.cols, &b.transform.cols);
    a.kind == b.kind
        && a.variant == b.variant
        && (0..3).all(|c| p[c].x == q[c].x && p[c].y == q[c].y && p[c].z == q[c].z)
        && p[3].x == q[3].x
        && p[3].z == q[3].z
}

/// A near tile's level 0 and level 1 placements as one list keeping both orders: the same placement in both is one
/// instance (with level 1's height where it differs).
fn merge(near: &[SceneryInstance], mid: &[SceneryInstance], x: i64, y: i64) -> Vec<Placement> {
    let (mut i, mut j, mut out) = (0, 0, vec![]);
    let push = |s: &SceneryInstance, mid_height: Option<f32>, levels: Vec<u8>, out: &mut Vec<Placement>| {
        let n = out.len() as i64;
        out.push(Placement { kind: s.kind, variant: s.variant, transform: s.transform, mid_height, levels, tile: [x, y, n] });
    };
    while i < near.len() || j < mid.len() {
        if i < near.len() && j < mid.len() && same_but_height(&near[i], &mid[j]) {
            let (a, b) = (near[i].transform.cols[3].y, mid[j].transform.cols[3].y);
            push(&near[i], (a.to_bits() != b.to_bits()).then_some(b), vec![0, 1], &mut out);
            i += 1;
            j += 1;
            continue;
        }
        let ahead_near = (1..16).find(|&k| i + k < near.len() && j < mid.len() && same_but_height(&near[i + k], &mid[j]));
        let ahead_mid = (1..16).find(|&k| j + k < mid.len() && i < near.len() && same_but_height(&near[i], &mid[j + k]));
        match (ahead_near, ahead_mid) {
            (Some(k), m) if m.is_none_or(|m| k <= m) => {
                for s in &near[i..i + k] {
                    push(s, None, vec![0], &mut out);
                }
                i += k;
            }
            (_, Some(k)) => {
                for s in &mid[j..j + k] {
                    push(s, None, vec![1], &mut out);
                }
                j += k;
            }
            _ => {
                if i < near.len() {
                    push(&near[i], None, vec![0], &mut out);
                    i += 1;
                }
                if j < mid.len() {
                    push(&mid[j], None, vec![1], &mut out);
                    j += 1;
                }
            }
        }
    }
    out
}

fn single(list: &[SceneryInstance], level: u8, x: i64, y: i64) -> Vec<Placement> {
    list.iter()
        .enumerate()
        .map(|(n, s)| Placement {
            kind: s.kind,
            variant: s.variant,
            transform: s.transform,
            mid_height: None,
            levels: vec![level],
            tile: [x, y, n as i64],
        })
        .collect()
}

/// The level tiles the world spans: every far tile's sixteen, and the row past its east and north edges, whose
/// points the far tile's last vertices stand on.
pub fn bounds(w: &World) -> [i64; 4] {
    let far = tiles::far_tiles(w);
    let per = (4096.0 / TILE_M) as i64;
    let mut b = [i64::MAX, i64::MAX, i64::MIN, i64::MIN];
    for k in far.iter() {
        b = [b[0].min(k.x * per), b[1].min(k.y * per), b[2].max(k.x * per + per), b[3].max(k.y * per + per)];
    }
    // And every tile a rider anywhere on the roads can want (the 4096 m block round them either way), so a level
    // standing alone never has to generate one (Summit Isle lies near the design's southern edge).
    let block = |v: f64| (v / 4096.0).floor() as i64;
    for s in w.map.roads.iter().flat_map(|r| r.samples.iter()) {
        let (x, y) = (block(s.x), block(s.y));
        b = [b[0].min((x - 1) * per), b[1].min((y - 1) * per), b[2].max((x + 2) * per), b[3].max((y + 2) * per)];
    }
    b
}

/// A tile's ground as the generator gives it, or None for open sea.
pub fn ground(w: &World, x: i64, y: i64) -> (TileClass, Option<(TerrainTile, CoverTile)>) {
    let (min_x, min_y) = (x as f64 * TILE_M, y as f64 * TILE_M);
    let at = |i: i64, j: i64| (min_x + i as f64 * 2.0, min_y + j as f64 * 2.0);
    let units = |px: f64, py: f64| level::height_units(w.map.height(px, py));
    let polder = |px: f64, py: f64| level::polder_units(w.map.land().biome(world::design::Biome::Polder, px, py));
    let mut terrain = TerrainTile::flat(x, y, 0);
    let mut cover = CoverTile::empty(x, y);
    let classes = crate::clutter::Classifier::new(w, min_x, min_y, TILE_M);
    let n = N as i64;
    for j in 0..N {
        for i in 0..N {
            let (px, py) = at(2 * i as i64, 2 * j as i64);
            let (h, class) = crate::clutter::design_point(&classes, x * n + i as i64, y * n + j as i64);
            terrain.set_height(i, j, h);
            cover.class[j * N + i] = class;
            if let Some(isl) = w.map.island(px, py) {
                if cover.island.is_empty() {
                    cover.island = vec![0; N * N];
                }
                cover.island[j * N + i] = w.map.islands.iter().position(|o| std::ptr::eq(o, isl)).unwrap() as u8 + 1;
            }
            cover.polder[j * N + i] = polder(px, py);
            cover.forest[j * N + i] = (crate::place::scenery::woods(px, py, w) * 9.0).round() as u8;
        }
    }
    let odd = |i: usize, j: usize| -> [(f64, f64); 3] {
        let (i, j) = (2 * i as i64, 2 * j as i64);
        [at(i + 1, j), at(i, j + 1), at(i + 1, j + 1)]
    };
    // Level 0 draws 2 m ground in the 4 m blocks near a road; each needs its own cell's 2 m points and its northern
    // and eastern neighbours' (`tiles::coarse_blocks`).
    let near: HashSet<(i64, i64)> = (-2..=2 * N as i64)
        .flat_map(|j| (-2..=2 * N as i64).map(move |i| (i, j)))
        .filter(|&(i, j)| {
            let (px, py) = at(i, j);
            w.fine_ground(px, py)
        })
        .collect();
    let fine_block = |bi: i64, bj: i64| (0..=2).any(|dj| (0..=2).any(|di| near.contains(&(2 * bi + di, 2 * bj + dj))));
    let seabed = level::height_units(level::quantize_height(world::land::SEABED));
    let mut sea = terrain.heights.iter().all(|&h| h == seabed) && cover.is_empty();
    for j in 0..N {
        for i in 0..N {
            let (bi, bj) = (i as i64, j as i64);
            let points = odd(i, j);
            let p = [polder(points[0].0, points[0].1), polder(points[1].0, points[1].1), polder(points[2].0, points[2].1)];
            if p != cover.cell_fine(i, j) {
                cover.fine.insert((j * N + i) as u32, p);
            }
            let refined = fine_block(bi, bj) || fine_block(bi, bj - 1) || fine_block(bi - 1, bj);
            if refined || sea {
                let h = [units(points[0].0, points[0].1), units(points[1].0, points[1].1), units(points[2].0, points[2].1)];
                sea &= h.iter().all(|&v| v == seabed);
                if refined {
                    terrain.fine.insert((j * N + i) as u32, h);
                }
            }
        }
    }
    sea &= cover.fine.is_empty();
    if sea {
        return (TileClass::Sea, None);
    }
    (TileClass::Level, Some((terrain, cover)))
}

fn par_map<T: Sync, R: Send>(items: &[T], f: impl Fn(&T) -> R + Sync + Send) -> Vec<R> {
    #[cfg(not(target_arch = "wasm32"))]
    return items.par_iter().map(f).collect();
    #[cfg(target_arch = "wasm32")]
    return items.iter().map(f).collect();
}

/// The placements every engine tile the level covers makes, keyed by the file each stands in.
/// The engine tile a baked instance came from (level 0 standing for the near pair).
fn origin(i: &Instance) -> TileKey {
    let [x, y, _] = i.tile.unwrap_or_default();
    let lowest = i.levels.iter().copied().min().unwrap_or(0) as usize;
    TileKey::new(if lowest <= 1 { 0 } else { lowest }, x, y)
}

type Placed = (BTreeMap<(i64, i64), Vec<Placement>>, HashSet<TileKey>);

fn placements(w: &World, classes: &HashMap<(i64, i64), TileClass>, baked: &HashSet<(i64, i64)>, report: &mut Report) -> Placed {
    let held = |x: i64, y: i64| classes.get(&(x, y)).is_some_and(|c| *c != TileClass::Generated);
    let per_near = (TILE_M / 256.0) as i64;
    let per_far = (4096.0 / TILE_M) as i64;
    let mut keys: Vec<TileKey> = vec![];
    for &(x, y) in baked.iter().filter(|&&(x, y)| held(x, y)) {
        for j in 0..per_near {
            for i in 0..per_near {
                keys.push(TileKey::new(0, x * per_near + i, y * per_near + j));
            }
        }
        keys.push(TileKey::new(2, x, y));
        // The far tile's sixteen level tiles bake it once, from its south-west one, when all are held.
        if x.rem_euclid(per_far) == 0 && y.rem_euclid(per_far) == 0 {
            let all = (0..per_far).all(|j| (0..per_far).all(|i| held(x + i, y + j) && baked.contains(&(x + i, y + j))));
            if all {
                keys.push(TileKey::new(3, x.div_euclid(per_far), y.div_euclid(per_far)));
            }
        }
    }
    keys.sort();
    let made: Vec<Vec<Placement>> = par_map(&keys, |&key| match key.level {
        0 => {
            let near = tiles::placed(key, w).instances;
            let mid = tiles::placed(TileKey::new(1, key.x, key.y), w).instances;
            merge(&near, &mid, key.x, key.y)
        }
        l => single(&tiles::placed(key, w).instances, l as u8, key.x, key.y),
    });
    let mut out: BTreeMap<(i64, i64), Vec<Placement>> = BTreeMap::new();
    for (key, list) in keys.iter().zip(made) {
        let reach = |v: f64, min: f64| v >= min - TILE_M && v < min + key.size() + TILE_M;
        for p in list {
            let o = p.transform.cols[3];
            if !(reach(o.x as f64, key.min_x()) && reach(-o.z as f64, key.min_y())) {
                report.strays += 1;
            }
            out.entry(p.file()).or_default().push(p);
        }
    }
    (out, keys.into_iter().collect())
}

/// Bakes `w` into the level at `dir`: every tile of its bounds, or only `only` (the rest then stay generated).
/// Re-baking keeps the instances placed by hand, by brushes and locked ones, replacing only earlier unlocked bakes.
pub fn bake(w: &World, dir: &LevelDir, name: &str, only: Option<&[(i64, i64)]>) -> Result<Report, String> {
    let bounds = bounds(w);
    let mut report = Report::default();
    let all: Vec<(i64, i64)> = (bounds[1]..=bounds[3]).flat_map(|y| (bounds[0]..=bounds[2]).map(move |x| (x, y))).collect();
    let wanted: HashSet<(i64, i64)> = only.map(|o| o.iter().copied().collect()).unwrap_or_else(|| all.iter().copied().collect());
    let todo: Vec<(i64, i64)> = all.iter().copied().filter(|t| wanted.contains(t)).collect();
    let grounds = par_map(&todo, |&(x, y)| {
        let (class, ground) = ground(w, x, y);
        let written = match ground {
            Some((t, c)) => {
                // What the author painted and kept clear outlives the bake.
                let c = match dir.cover(x, y) {
                    Ok(Some(earlier)) => c.keeping_authored(&earlier),
                    _ => c,
                };
                dir.write_terrain(&t).and_then(|_| dir.write_cover(&c)).map(|_| ())
            }
            None => dir
                .remove(&level::dir::terrain_path(x, y))
                .and_then(|_| dir.remove(&level::dir::cover_path(x, y)))
                .map(|_| ()),
        };
        written.map(|_| ((x, y), class))
    });
    let mut classes: HashMap<(i64, i64), TileClass> = HashMap::new();
    for g in grounds {
        let (t, class) = g?;
        classes.insert(t, class);
    }
    // The ditches' water, whose heights are finer than the terrain's grid; only the level's own tiles hold any.
    let ditched = par_map(&todo, |&(x, y)| {
        let mut tile = level::DitchTile::new(x, y);
        if classes.get(&(x, y)) == Some(&TileClass::Level) {
            let per = level::ditches::NEAR as i64;
            for (k, near) in tile.near.iter_mut().enumerate() {
                let key = TileKey::new(0, x * per + k as i64 % per, y * per + k as i64 / per);
                *near = crate::water::ditch_water(key, w);
            }
        }
        dir.write_ditches(&tile).map(|_| ())
    });
    ditched.into_iter().collect::<Result<Vec<_>, _>>()?;
    let mut manifest = Manifest::new(name, bounds, world::land::SEABED, crate::link::sun_direction().to_array());
    // A partial bake keeps the earlier bake's classes for the tiles it leaves alone.
    let earlier = only.and_then(|_| dir.manifest().ok());
    for &(x, y) in &all {
        let kept = earlier.as_ref().and_then(|m| m.class(x, y));
        let class = classes.get(&(x, y)).copied().or(kept).unwrap_or(TileClass::Generated);
        manifest.set_class(x, y, class);
        match class {
            TileClass::Level => report.level_tiles += 1,
            TileClass::Sea => report.sea_tiles += 1,
            TileClass::Generated => report.generated_tiles += 1,
        }
    }
    manifest.far = tiles::far_tiles(w).iter().map(|k| [k.x, k.y]).collect();
    let e = w.map.extent;
    manifest.islands.push(level::IslandEntry { id: name.into(), source: "level".into(), bounds: [e.min_x, e.min_y, e.max_x, e.max_y] });
    for i in w.map.islands.iter() {
        manifest.islands.push(level::IslandEntry { id: i.id.clone(), source: "level".into(), bounds: [i.min_x, i.min_y, i.max_x, i.max_y] });
    }

    let (placed, origins) = placements(w, &classes, &wanted, &mut report);
    // Every file a placement lands in, and every earlier bake's file among the tiles baked now.
    let mut files: Vec<(i64, i64)> = placed.keys().copied().collect();
    files.extend(todo.iter().copied().filter(|&(x, y)| dir.root.join(instances_path(x, y)).exists() && !placed.contains_key(&(x, y))));
    let written = par_map(&files, |&(x, y)| -> Result<(usize, usize), String> {
        let mut tile = dir.instances(x, y)?;
        // Only the bakes of the engine tiles baked now are replaced; a partial bake leaves its neighbours' be.
        tile.instances.retain(|i| i.locked || i.source != level::Source::Bake.name() || !origins.contains(&origin(i)));
        let kept: HashSet<String> = tile.instances.iter().map(|i| i.id.clone()).collect();
        // Removed and edited bakes leave a locked line where the generator put them; it places nothing there again.
        let standing: Vec<(String, f32, f32)> =
            tile.instances.iter().filter(|i| i.locked || i.levels.is_empty()).map(|i| (i.model.clone(), i.at[0], i.at[1])).collect();
        let (mut count, mut with_basis) = (0, 0);
        for p in placed.get(&(x, y)).into_iter().flatten() {
            let (i, basis) = p.instance();
            let covered = standing.iter().any(|(m, sx, sy)| *m == i.model && (sx - i.at[0]).abs() < 0.25 && (sy - i.at[1]).abs() < 0.25);
            if kept.contains(&i.id) || covered {
                continue;
            }
            count += 1;
            with_basis += basis as usize;
            tile.instances.push(i);
        }
        dir.write_instances(&tile)?;
        Ok((count, with_basis))
    });
    for r in written {
        let (count, basis) = r?;
        report.instances += count;
        report.with_basis += basis;
    }
    let mut roads = super::roads_file(&w.map);
    // The pieces the author named outlive a bake.
    roads.pieces = dir.roads().ok().and_then(|r| r.pieces);
    dir.write_roads(&roads)?;
    dir.write_routes(&routes_file(w))?;
    dir.write_places(&super::features::places_file(w))?;
    dir.write_water(&super::features::water_file(w))?;
    dir.write_land_cover(&super::features::land_cover_file(w))?;
    let climate = crate::land_cover::aeolia(w).climate.as_ref().map(|c| c.to_file());
    dir.write_climate(climate.as_ref())?;
    manifest.files.climate = climate.map(|_| level::dir::CLIMATE.into());
    dir.write_manifest(&manifest)?;
    Ok(report)
}

/// The route library as the world holds it: Aeolia's loops by their stops, then the classic climbs.
pub fn routes_file(w: &World) -> level::RoutesFile {
    use level::routes::RouteEntry;
    let routes = world::route_library::entries(&w.map)
        .into_iter()
        .map(|e| RouteEntry { id: e.id, name: e.name, style: e.style.name().into(), stops: e.stops })
        .collect();
    level::RoutesFile { routes }
}
