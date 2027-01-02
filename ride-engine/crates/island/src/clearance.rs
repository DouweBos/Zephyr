//! The roads kept clear (spec `zephyr-world.md`): every placed model's footprint, from its model file's geometry
//! below head height, against the paving as the road mesh draws it, junctions and hairpins included. A model the
//! allowlist names may stand on the paving's edge or across it; anything else touching it is reported.
use glam::{Mat4, Vec2, Vec3};
use meshes::scenery::{SceneryInstance, SceneryKind as K, KIND_NAMES};
use meshes::{TileKey, World};
use std::collections::{BTreeSet, HashMap};

/// Geometry this far up clears a rider: a lamp's arm or an eave overhangs the road, a banner spans it.
pub const CLEARANCE_M: f32 = 2.6;
/// Geometry this far below the paving is under it (a bridge's pier, a wall's footing), metres.
const BELOW_M: f32 = 0.5;
/// Footprints are sampled this finely, metres.
const STEP_M: f32 = 0.2;
/// The road index's cell, metres.
const CELL_M: f32 = 4.0;
/// What a footprint may reach onto the paving by, its sampling's grain, metres.
const SLACK_M: f32 = 0.05;
/// A boardwalk's deck between its rails (`road_profile::BOARDWALK_EDGE` less the rails' own width), metres.
const BOARDWALK_M: f32 = 2.2;
/// How far into the carriageway an edge's model (or a deck's parapet) may lean, metres.
const EDGE_M: f32 = 0.15;
/// A deck's part this far over the paving stands on it rather than carrying it, metres.
const DECK_TOP_M: f32 = 0.3;
/// A tree's trunk at scale 1 (the tree library's trunks are about this thick at the foot), metres.
const TRUNK_M: f32 = 0.35;

/// What a model may do at the road.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Allowed {
    /// Nothing of it below `CLEARANCE_M` on the paving.
    Clear,
    /// Set on the paving's edge (kerbs, bollards, parapets, rails): into it by no more than this, metres.
    Edge(f32),
    /// Laid on the road by design (start lines, lane markings, a bridge's deck): not checked.
    OnRoad,
    /// A bridge's built deck: its slab carries the road, but whatever of it stands over the paving (a parapet, a
    /// covered bridge's walls) keeps to the carriageway's edge like an `Edge`.
    Deck,
}

/// The allowlist, by kind: everything not named keeps clear.
pub fn allowed(kind: K) -> Allowed {
    match kind {
        // A gateway's end stone sits on the drawn kerb's raised band, which tapers into the open road across the band.
        K::KerbStone => Allowed::Edge(0.4),
        K::Bollard | K::GatewayPost | K::Railing | K::Parapet | K::SnowPole | K::KmMarker | K::HairpinSign | K::Cable => {
            Allowed::Edge(EDGE_M)
        }
        // Painted on the road or carrying it; glyphs ride on a sign's face; boats, birds and their lanes are life.
        // A portal's veil fills its gate for riders to ride into.
        // A tunnel's lining and lamps stand round its road, its portals across it; a cattle grid and a ford lie across
        // a track, ridden over.
        K::StartLine | K::FinishLine | K::Digit | K::Quay | K::SeaLane | K::Birds | K::Boat | K::Sailboat | K::PortalVeil
        | K::TunnelPortal | K::TunnelLining | K::TunnelLamp | K::CattleGrid | K::Ford => {
            Allowed::OnRoad
        }
        K::Deck | K::Pier => Allowed::Deck,
        _ => Allowed::Clear,
    }
}

/// One model reaching onto a road.
#[derive(Clone, Debug)]
pub struct Overlap {
    pub model: String,
    pub road: String,
    pub x: f64,
    pub y: f64,
    /// How far onto the paving it reaches, metres (1 where the road is paved all across).
    pub metres: f32,
}

impl std::fmt::Display for Overlap {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{} on {} at ({:.0}, {:.0}): {:.2} m onto the paving", self.model, self.road, self.x, self.y, self.metres)
    }
}

/// Each model file's triangles, in its own space.
pub struct Footprints(HashMap<(u8, u8), Vec<[Vec3; 3]>>);

impl Footprints {
    pub fn load(library: &assets::Library) -> Footprints {
        let mut out = HashMap::new();
        for stem in assets::MODELLED {
            let Some(sidecar) = library.json(&format!("{stem}.json")) else { continue };
            let Some((name, variant)) = sidecar.get("replaces").and_then(|r| r.as_str()).and_then(|r| r.split_once('-')) else { continue };
            let (Some(kind), Ok(variant)) = (KIND_NAMES.iter().position(|k| *k == name), variant.parse::<u8>()) else { continue };
            let Some(model) = library.model(&format!("{stem}.glb")) else { continue };
            let triangles = model
                .merged()
                .iter()
                .flat_map(|p| p.indices.chunks_exact(3).map(|t| [t[0], t[1], t[2]].map(|k| Vec3::from(p.positions[k as usize]))).collect::<Vec<_>>())
                .collect();
            out.insert((kind as u8, variant), triangles);
        }
        Footprints(out)
    }

    /// An instance's surface near the paving, as points: map x, map y (north) and height.
    fn points(&self, i: &SceneryInstance, paving: &Paving) -> Vec<Vec3> {
        let m = Mat4::from_cols_array_2d(&i.transform.cols.map(|c| [c.x, c.y, c.z, c.w]));
        let spread = m.x_axis.truncate().length().max(m.z_axis.truncate().length());
        let o = m.w_axis;
        let disc = |r: f32| {
            let n = (r / STEP_M).ceil() as i32;
            (-n..=n)
                .flat_map(move |a| (-n..=n).map(move |b| Vec2::new(a as f32, b as f32) * STEP_M))
                .filter(move |d| d.length() <= r)
                .map(move |d| Vec3::new(o.x + d.x, -o.z + d.y, o.y + 0.5))
                .collect::<Vec<_>>()
        };
        match i.kind {
            K::Broadleaf | K::Conifer | K::Poplar => disc(TRUNK_M * spread),
            K::Shrub | K::Tussock => meshes::place::scenery::clump_reach_m(i).map_or(vec![], |r| disc(r as f32)),
            _ => match self.0.get(&(i.kind as u8, i.variant)) {
                Some(triangles) => {
                    let mut out = vec![];
                    for t in triangles {
                        let w = t.map(|v| {
                            let p = m.transform_point3(v);
                            Vec3::new(p.x, -p.z, p.y)
                        });
                        let (lo, hi) = (w[0].min(w[1]).min(w[2]), w[0].max(w[1]).max(w[2]));
                        if paving.near(lo.truncate(), hi.truncate()) {
                            out.extend(surface(&w));
                        }
                    }
                    out
                }
                // A kind no file stands in for.
                None => match i.kind {
                    K::Rock => meshes::place::scenery::clump_reach_m(i).map_or(vec![], |r| disc(r as f32)),
                    _ => vec![],
                },
            },
        }
    }
}

/// Points over a triangle's surface at most `STEP_M` apart.
fn surface(t: &[Vec3; 3]) -> Vec<Vec3> {
    let longest = (t[1] - t[0]).length().max((t[2] - t[1]).length()).max((t[0] - t[2]).length());
    let n = (longest / STEP_M).ceil().max(1.0) as i32;
    let mut out = Vec::with_capacity(((n + 1) * (n + 2) / 2) as usize);
    for a in 0..=n {
        for b in 0..=n - a {
            let (u, v) = (a as f32 / n as f32, b as f32 / n as f32);
            out.push(t[0] + (t[1] - t[0]) * u + (t[2] - t[0]) * v);
        }
    }
    out
}

/// The paving of the level 0 tiles round the roads, as the road mesh draws it: triangles indexed by cell, each
/// with its packed u at its corners.
pub struct Paving {
    triangles: Vec<([Vec2; 3], f32, [f32; 3], [f32; 3])>,
    cells: HashMap<(i32, i32), Vec<u32>>,
}

impl Paving {
    pub fn build(w: &World, keys: &BTreeSet<TileKey>) -> Paving {
        let meshes: Vec<meshes::mesh::WorldMesh> = {
            use rayon::prelude::*;
            keys.par_iter().map(|&k| meshes::tiles::roads(k, w)).collect()
        };
        let mut p = Paving { triangles: vec![], cells: HashMap::new() };
        for m in &meshes {
            for t in m.indices.chunks_exact(3) {
                let at = |k: u32| m.positions[k as usize];
                let c = [at(t[0]), at(t[1]), at(t[2])].map(|v| Vec2::new(v.x, -v.z));
                let h = [at(t[0]), at(t[1]), at(t[2])].map(|v| v.y);
                let u = [t[0], t[1], t[2]].map(|k| m.uvs.get(k as usize).map_or(0.0, |uv| uv.x));
                if (c[1] - c[0]).perp_dot(c[2] - c[0]).abs() < 1e-6 {
                    continue;
                }
                let n = p.triangles.len() as u32;
                let (lo, hi) = (c[0].min(c[1]).min(c[2]), c[0].max(c[1]).max(c[2]));
                for i in (lo.x / CELL_M).floor() as i32..=(hi.x / CELL_M).floor() as i32 {
                    for j in (lo.y / CELL_M).floor() as i32..=(hi.y / CELL_M).floor() as i32 {
                        p.cells.entry((i, j)).or_default().push(n);
                    }
                }
                p.triangles.push((c, u[0], u, h));
            }
        }
        p
    }

    /// Whether any road triangle's cell lies in a box.
    pub fn near(&self, lo: Vec2, hi: Vec2) -> bool {
        let (i0, i1, j0, j1) = ((lo.x / CELL_M).floor() as i32, (hi.x / CELL_M).floor() as i32, (lo.y / CELL_M).floor() as i32, (hi.y / CELL_M).floor() as i32);
        (i0..=i1).any(|i| (j0..=j1).any(|j| self.cells.contains_key(&(i, j))))
    }

    /// How far onto the paving a point is, metres (negative off it), and into the carriageway where it's on a road's
    /// ribbon rather than a junction's patch, for a point of height `h` within a rider's reach of the paving under
    /// it; None off every road triangle.
    pub fn depth(&self, q: Vec2, h: f32) -> Option<Depth> {
        self.depth_from(q, h, -BELOW_M)
    }

    /// As `depth`, for a point at least `above` metres over the paving under it.
    pub fn depth_from(&self, q: Vec2, h: f32, above: f32) -> Option<Depth> {
        let list = self.cells.get(&((q.x / CELL_M).floor() as i32, (q.y / CELL_M).floor() as i32))?;
        let mut best: Option<Depth> = None;
        for &n in list {
            let (c, packing, u, heights) = &self.triangles[n as usize];
            let area = (c[1] - c[0]).perp_dot(c[2] - c[0]);
            let a = (c[1] - q).perp_dot(c[2] - q) / area;
            let b = (c[2] - q).perp_dot(c[0] - q) / area;
            if a < -1e-4 || b < -1e-4 || 1.0 - a - b < -1e-4 {
                continue;
            }
            let road = heights[0] * a + heights[1] * b + heights[2] * (1.0 - a - b);
            if h < road + above || h > road + CLEARANCE_M {
                continue;
            }
            let d = depth(*packing, u[0] * a + u[1] * b + u[2] * (1.0 - a - b));
            best = Some(best.map_or(d, |e| Depth {
                paving: e.paving.max(d.paving),
                carriage: match (e.carriage, d.carriage) {
                    (Some(x), Some(y)) => Some(x.max(y)),
                    (x, y) => x.or(y),
                },
            }));
        }
        best
    }
}

/// How far into a road a point is, metres.
#[derive(Clone, Copy, Debug)]
pub struct Depth {
    /// Into its paving: carriageway, paved shoulder or junction (a footpath is off the road).
    pub paving: f32,
    /// Into the carriageway between its edge lines, on a road's ribbon.
    pub carriage: Option<f32>,
}

/// The road shader's packing (metres across plus 20 per surface and 160 per class, render `ground::terrain::edge`)
/// read as depths, a junction's patch as paved 1 m in.
fn depth(packing: f32, u: f32) -> Depth {
    let surface = ((packing + 10.0) / 20.0).floor();
    let x = u - 20.0 * surface;
    let across = x.abs();
    let class = ((surface + 0.5) / 8.0).floor() as i32;
    let kind = (surface.rem_euclid(8.0) + 0.5) as i32;
    // Concrete slabs pack as asphalt in the classes past the last.
    let class = if class >= meshes::road_profile::CONCRETE_CLASS as i32 { class - meshes::road_profile::CONCRETE_CLASS as i32 } else { class };
    if kind >= 6 {
        return Depth { paving: 1.0, carriage: None };
    }
    let hw = [4.6, 3.0, 2.1, 2.9, 3.3, 2.9, 3.0, 4.6][class.clamp(0, 7) as usize];
    // A town street's and a boulevard's footpaths are the walkers' (a facade may stand on one): paved to the kerb.
    let kerbed = class == 0 || ((class == 1 || class == 6 || class == 7) && (kind == 2 || kind == 4));
    let paved = match (kind, class) {
        (3, _) => 2.4,
        (5, _) => BOARDWALK_M + 0.1,
        _ if kerbed => hw + 0.04,
        (_, 3 | 4 | 7) => hw + 1.1,
        _ => hw + 0.04,
    };
    let mut paving = paved - across;
    // A polder road's fietspad, 5.5 to 8 m to its right (RoadClass::POLDER_PATH_M).
    if class == 6 && x > 0.0 {
        paving = paving.max((x - 5.5).min(8.0 - x));
    }
    let carriage = match kind {
        3 => 2.4 - across,
        5 => BOARDWALK_M - across,
        _ => hw - across,
    };
    Depth { paving, carriage: Some(carriage) }
}

/// The level 0 tiles every road crosses, and their neighbours.
pub fn road_tiles(w: &World) -> BTreeSet<TileKey> {
    let mut keys = BTreeSet::new();
    for r in &w.map.roads {
        for s in &r.samples {
            let (kx, ky) = ((s.x / 256.0).floor() as i64, (s.y / 256.0).floor() as i64);
            for dx in -1..=1 {
                for dy in -1..=1 {
                    keys.insert(TileKey::new(0, kx + dx, ky + dy));
                }
            }
        }
    }
    keys
}

/// Every model in `keys`' tiles (the level's where it holds them, the generator's on the climb islands, each with
/// its clutter) whose footprint reaches onto the paving past what the allowlist lets it.
pub fn sweep(w: &World, footprints: &Footprints, keys: &BTreeSet<TileKey>) -> Vec<Overlap> {
    use rayon::prelude::*;
    let paving = Paving::build(w, keys);
    let mut out: Vec<Overlap> = keys
        .par_iter()
        .flat_map_iter(|&key| {
            let scenery = w.level.as_ref().and_then(|l| l.scenery(key, w)).unwrap_or_else(|| meshes::tiles::scenery(key, w));
            let mut found = vec![];
            for i in &scenery.instances {
                let points = footprints.points(i, &paving);
                let depths = points.iter().filter_map(|q| paving.depth(q.truncate(), q.z));
                // An edge's models are judged against the carriageway, everything else against the paving.
                let (deepest, slack) = match allowed(i.kind) {
                    Allowed::OnRoad => continue,
                    Allowed::Edge(m) => (depths.filter_map(|d| d.carriage).fold(f32::MIN, f32::max), m),
                    // Its parts standing 0.3 m and more over the paving: the slab under the road lies lower.
                    Allowed::Deck => {
                        let over = points.iter().filter_map(|q| paving.depth_from(q.truncate(), q.z, DECK_TOP_M));
                        (over.filter_map(|d| d.carriage).fold(f32::MIN, f32::max), EDGE_M)
                    }
                    Allowed::Clear => (depths.map(|d| d.paving).fold(f32::MIN, f32::max), SLACK_M),
                };
                if deepest > slack {
                    let (x, y) = (i.transform.cols[3].x as f64, -i.transform.cols[3].z as f64);
                    let road = w.map.nearest_road(x, y).map_or(String::from("?"), |h| w.map.roads[h.road].name.clone());
                    found.push(Overlap { model: format!("{}-{}", KIND_NAMES[i.kind as usize], i.variant), road, x, y, metres: deepest });
                }
            }
            found
        })
        .collect();
    out.sort_by(|a, b| b.metres.total_cmp(&a.metres));
    out
}
