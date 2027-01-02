//! The Rust builder against the WorldLink bytes the Swift app streamed, frozen in `ride-engine/tests/golden/meshes/`
//! when its builders were deleted (written by the app's former `WorldBuildGoldenTests.swift`): tiles and placements are
//! compared byte for byte, and the models Swift sent must each have the asset file that replaced it. Where a tile differs,
//! structure (counts, indices, kinds, variants) must still match exactly and floats within `TOLERANCE`, and the report says
//! how many floats are bit-identical. `cargo test -p meshes --test parity -- --nocapture` prints the per-kind report.

use meshes::{link, tiles, World};
use std::collections::BTreeMap;
use std::path::PathBuf;
use std::sync::OnceLock;
use zwl::{Mesh, Message};

/// Metres (and unit normals, uvs): libm and FMA rounding aside, the port follows Swift expression by expression.
const TOLERANCE: f32 = 1e-3;
/// The ground's heights are whole 1/64 m since the island level (spec `island-level.md`), Swift's weren't rounded: up
/// to half of one off, and its normals by the slope that makes over a cell.
const HEIGHT_TOLERANCE: f32 = 1.0 / 128.0 + 1e-3;
const NORMAL_TOLERANCE: f32 = 0.02;
/// Cover packed in the uvs steps where a rounded height crosses a threshold (a climb island's snow line): this share
/// of a tile's uvs may.
const UV_STEPS: f64 = 0.01;
/// Low ground beside ridges on purpose since the Swift goldens (spec `island-editor.md`, polder ground): Swift's ridges
/// dug up to a few metres below the ground (or seabed) they stood over, ours never lower it, so ground Swift had under
/// 3 m may stand up to 3 m higher, with the normals round it and the rocks on it.
fn water_table(ours: f32, theirs: f32) -> bool {
    ours > theirs && theirs < 3.0 && ours - theirs <= 3.0
}

fn repo() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../..")
}

fn world() -> &'static World {
    static W: OnceLock<World> = OnceLock::new();
    W.get_or_init(|| {
        let res = repo().join("Packages/ZephyrKit/Sources/ZephyrKit/Resources");
        // Aeolia as it was when Swift streamed these, its climbs still bridged: they moved behind Summit Isle's gates
        // since, deliberately, which Swift never built.
        let design = std::fs::read_to_string(repo().join("ride-engine/tests/golden/world/aeolia.json")).unwrap();
        let mut names: Vec<_> = std::fs::read_dir(res.join("Climbs")).unwrap().map(|e| e.unwrap().path()).collect();
        names.sort();
        let climbs: Vec<Vec<u8>> = names.iter().map(|p| std::fs::read(p).unwrap()).collect();
        World::from_design(&design, &climbs).unwrap()
    })
}

fn golden(name: &str) -> Vec<u8> {
    zwl::read_recording(&repo().join(format!("ride-engine/tests/golden/meshes/{name}.zwl.gz"))).expect("golden")
}

fn raw(bytes: &[u8]) -> Vec<(u8, Vec<u8>)> {
    let mut reader = zwl::Reader::new();
    reader.feed(bytes);
    let mut out = vec![];
    while let Some((k, p)) = reader.next_raw() {
        out.push((k, p.to_vec()));
    }
    out
}

fn decode(kind: u8, payload: &[u8]) -> Message {
    zwl::decode(kind, payload, zwl::VERSION).expect("decodes")
}

/// Floats compared, how many bit-identical, and the worst difference.
#[derive(Default, Clone, Copy)]
struct Floats {
    count: usize,
    exact: usize,
    worst: f32,
}

impl Floats {
    fn add(&mut self, ours: &[f32], theirs: &[f32]) {
        for (a, b) in ours.iter().zip(theirs) {
            self.count += 1;
            if a.to_bits() == b.to_bits() {
                self.exact += 1;
            } else {
                let d = (a - b).abs();
                self.worst = self.worst.max(if d.is_nan() { f32::INFINITY } else { d });
            }
        }
    }
    fn merge(&mut self, o: Floats) {
        self.count += o.count;
        self.exact += o.exact;
        self.worst = self.worst.max(o.worst);
    }
    fn describe(&self) -> String {
        format!("{}/{} floats exact, worst {:e}", self.exact, self.count, self.worst)
    }
}

/// The ground: structure exact, heights within `HEIGHT_TOLERANCE`, normals `NORMAL_TOLERANCE`, and all but `UV_STEPS`
/// of the uvs within `TOLERANCE`. Tallied as `TOLERANCE`'s floats when it holds.
fn ground(ours: &Mesh, theirs: &Mesh) -> Result<Floats, String> {
    let mut f = Floats::default();
    mesh(&Mesh { positions: vec![], normals: vec![], uvs: vec![], ..ours.clone() }, &Mesh { positions: vec![], normals: vec![], uvs: vec![], ..theirs.clone() }, &mut f)
        .and(if ours.positions.len() == theirs.positions.len() { Ok(()) } else { Err(format!("{} vertices, swift {}", ours.positions.len(), theirs.positions.len())) })?;
    let raised: Vec<[f32; 3]> = ours.positions.iter().zip(&theirs.positions).filter(|(a, b)| (a[1] - b[1]).abs() > HEIGHT_TOLERANCE && water_table(a[1], b[1])).map(|(a, _)| *a).collect();
    let near_raised = |p: &[f32; 3]| raised.iter().any(|r| (r[0] - p[0]).hypot(r[2] - p[2]) < 5.0);
    let worst = |a: &[[f32; 3]], b: &[[f32; 3]], heights: bool| {
        a.iter().zip(b).zip(&ours.positions).filter(|&(_, p)| !near_raised(p)).flat_map(|((x, y), _)| if heights { vec![(x[0] - y[0]).abs(), (x[2] - y[2]).abs(), if water_table(x[1], y[1]) { 0.0 } else { (x[1] - y[1]).abs() }] } else { (0..3).map(|k| (x[k] - y[k]).abs()).collect() }).fold(0.0f32, f32::max)
    };
    let (h, n) = (worst(&ours.positions, &theirs.positions, true), worst(&ours.normals, &theirs.normals, false));
    // Aeolia's woods share (uv.x's hundreds) is the bake's own since the towns and woods (spec `island-level.md`), and
    // a town's built-up ground is clamped to 7 m from the road: only the roadside metres elsewhere and uv.y compare.
    // A climb island's cover (uv.y negative) is the engine's own since it packs 99ths and blends the cover cells.
    let uvs = |m: &Mesh| m.uvs.iter().flat_map(|uv| [uv[0].rem_euclid(100.0), uv[1]]).collect::<Vec<_>>();
    let (ua, ub) = (uvs(ours), uvs(theirs));
    let built_up = |k: usize| k.is_multiple_of(2) && ua[k] <= 7.0 && ub[k] > 7.0;
    let island = |k: usize| !k.is_multiple_of(2) && ub[k] < 0.0;
    let stepped = ua.iter().zip(&ub).enumerate().filter(|&(k, (x, y))| (*x - *y).abs() > TOLERANCE && !built_up(k) && !island(k)).count();
    if h > HEIGHT_TOLERANCE || n > NORMAL_TOLERANCE || stepped as f64 > ua.len() as f64 * UV_STEPS {
        return Err(format!("heights {h:e}, normals {n:e} off, {stepped}/{} uvs stepped", ua.len()));
    }
    let (pa, pb) = ([flat3(&ours.positions), flat3(&ours.normals)].concat(), [flat3(&theirs.positions), flat3(&theirs.normals)].concat());
    f.count += pa.len() + ua.len();
    f.exact += pa.iter().zip(&pb).filter(|(x, y)| x.to_bits() == y.to_bits()).count() + ua.len() - stepped;
    Ok(f)
}

fn flat3(v: &[[f32; 3]]) -> Vec<f32> {
    v.iter().flatten().copied().collect()
}

/// A mesh's structure must match exactly; its floats are tallied.
fn mesh(ours: &Mesh, theirs: &Mesh, f: &mut Floats) -> Result<(), String> {
    if ours.positions.len() != theirs.positions.len() || ours.indices.len() != theirs.indices.len() {
        return Err(format!(
            "{} vertices / {} indices, swift {} / {}",
            ours.positions.len(),
            ours.indices.len(),
            theirs.positions.len(),
            theirs.indices.len()
        ));
    }
    if ours.indices != theirs.indices {
        return Err("indices differ".into());
    }
    f.add(&flat3(&ours.positions), &flat3(&theirs.positions));
    f.add(&flat3(&ours.normals), &flat3(&theirs.normals));
    f.add(&ours.uvs.iter().flatten().copied().collect::<Vec<_>>(), &theirs.uvs.iter().flatten().copied().collect::<Vec<_>>());
    Ok(())
}

struct Report {
    lines: Vec<String>,
    failures: Vec<String>,
    floats: Floats,
    identical: usize,
    total: usize,
}

impl Report {
    fn new() -> Self {
        Self { lines: vec![], failures: vec![], floats: Floats::default(), identical: 0, total: 0 }
    }
    fn result(&mut self, what: String, same_bytes: bool, outcome: Result<Floats, String>) {
        self.total += 1;
        match outcome {
            _ if same_bytes => {
                self.identical += 1;
                self.lines.push(format!("{what}: byte-identical"));
            }
            Ok(f) => {
                self.floats.merge(f);
                let ok = f.worst <= TOLERANCE;
                self.lines.push(format!("{what}: {} {}", if ok { "close," } else { "FLOATS" }, f.describe()));
                if !ok {
                    self.failures.push(format!("{what}: {}", f.describe()));
                }
            }
            Err(e) => {
                self.lines.push(format!("{what}: MISMATCH {e}"));
                self.failures.push(format!("{what}: {e}"));
            }
        }
    }
    fn finish(self, name: &str) {
        for l in &self.lines {
            eprintln!("{l}");
        }
        eprintln!(
            "{name}: {}/{} byte-identical; the rest {}",
            self.identical,
            self.total,
            self.floats.describe()
        );
        assert!(self.failures.is_empty(), "{name} parity failures:\n{}", self.failures.join("\n"));
    }
}

#[test]
fn hello_and_land_cover_match_swift() {
    let theirs = raw(&golden("models"));
    let mut report = Report::new();
    let hello = link::hello();
    report.result("hello".into(), hello[5..] == theirs[0].1, Err("differs".into()));
    let cover = link::land_cover(&meshes::land_cover::aeolia(world()));
    let last = theirs.last().unwrap();
    report.result("land cover".into(), last.0 == 11 && cover[5..] == last.1, Err("differs".into()));
    report.finish("hello and land cover");
}

/// The kinds Zephyr World draws from its generated files rather than modelled ones: trees and the life.
const GENERATED: [&str; 10] = ["broadleaf", "shrub", "conifer", "poplar", "fan", "cow", "sheep", "horse", "flag", "bunting"];

const FAR: [(&str, &str); 2] = [("farHouse", "house"), ("farClimbHouse", "climbHouse")];

/// Every "kind-variant" a modelled file's sidecar replaces (world/assets/models/<category>/<id>.json).
fn modelled() -> std::collections::BTreeSet<String> {
    let root = repo().join("world/assets/models");
    let mut out = std::collections::BTreeSet::new();
    for category in std::fs::read_dir(&root).unwrap().flatten() {
        for file in std::fs::read_dir(category.path()).unwrap().flatten() {
            let text = std::fs::read_to_string(file.path()).unwrap_or_default();
            if let Some(at) = file.path().extension().filter(|e| *e == "json").and(text.find("\"replaces\"")) {
                let value = text[at..].split('"').nth(3).unwrap_or_default();
                out.insert(value.to_string());
            }
        }
    }
    out
}

/// The models now come from files: every model Swift sent is stood in for by a modelled file or a generated one.
#[test]
fn every_model_swift_sent_is_a_file() {
    let theirs: Vec<_> = raw(&golden("models")).into_iter().filter(|(k, _)| *k == 2).collect();
    let files = modelled();
    let kinds = meshes::scenery::KIND_NAMES;
    let missing: Vec<String> = theirs
        .iter()
        .map(|(_, p)| (kinds[p[0] as usize], p[1]))
        // The far tiles' houses are their houses' far levels.
        .map(|(kind, variant)| (FAR.iter().find(|f| f.0 == kind).map_or(kind, |f| f.1), variant))
        .filter(|(kind, variant)| !GENERATED.contains(kind) && !files.contains(&format!("{kind}-{variant}")))
        .map(|(kind, variant)| format!("{kind}-{variant}"))
        .collect();
    assert!(!theirs.is_empty());
    assert!(missing.is_empty(), "models with no file: {missing:?}");
}

/// Instances grouped by kind, each kind's placements in order.
fn by_kind(instances: &[zwl::Instance]) -> BTreeMap<u8, Vec<&zwl::Instance>> {
    let mut out: BTreeMap<u8, Vec<&zwl::Instance>> = BTreeMap::new();
    for i in instances {
        out.entry(i.kind).or_default().push(i);
    }
    out
}

/// The placements without the sea's life, which came after the Swift builders went (spec `world-life.md`): the
/// harbours' props, lights, lanes and birds, the boats moored along the quays, the sails at sea, and the yachts kept
/// off the boats' lanes.
fn without_sea_life(instances: &[zwl::Instance]) -> Vec<zwl::Instance> {
    let w = world();
    let moored = meshes::place::harbours::moored(w);
    let lanes = &meshes::place::sea::sea(w).lanes;
    instances
        .iter()
        .filter(|i| {
            let (x, y) = (i.transform.origin[0] as f64, -i.transform.origin[2] as f64);
            match i.kind {
                51..=54 => false,
                // The road pieces' parts came with the pieces (spec `island-level.md`).
                55..=58 => false,
                // The climbs' chevron boards came with the art's thirteenth pass (spec `zephyr-world.md`).
                12 if i.variant > 0 => false,
                // Rails and walls span edge point to edge point, with steel on Aeolia's passes and cliffs, since its fourteenth.
                32 => false,
                // Shrubs keep their drawn canopy off the road and its shoulder since its fifteenth (`clumps.rs`).
                1 => false,
                // What lines the road stands off its drawn curve and paved shoulder since its sixteenth (`road_clearance.rs`):
                // the cut's rocks, lamps, walls, boards and their digits, arches and flags, snow poles and banks.
                8 | 9 | 11 | 25 | 28 | 33 | 41 | 45 | 49 => false,
                // Decks and their piers carry the paving to its drawn edge, a town street's or a shoulder's included.
                14 | 15 => false,
                4 => w.map.nearest_road(x, y).is_none_or(|r| r.distance_m > r.half_width + 10.0),
                26 => !moored.iter().any(|m| (m.x - x).abs() < 0.01 && (m.y - y).abs() < 0.01),
                40 => {
                    let f = i.transform.basis[2];
                    let heading = (f[2] as f64).atan2(-(f[0] as f64));
                    let (cx, cy) = world::life::sailing_centre(x, y, heading);
                    i.variant < 3 && meshes::place::harbours::off_lanes(lanes, cx, cy, world::life::SAILING_RADIUS_M + 60.0)
                }
                _ => true,
            }
        })
        .cloned()
        .collect()
}

/// The regions' placements and the climb islands' planting grow from the cover since the island level (spec
/// `island-level.md`): ours are left
/// out by recomputing them, and Swift's of the kinds they place where none of ours stands. What's left must match
/// as before; the regions' own are checked to grow about as much as Swift's (each kind within a quarter, or chance).
fn without_regions(key: tiles::TileKey, ours: &[zwl::Instance], theirs: &[zwl::Instance], report: &mut Report, name: &str) -> (Vec<zwl::Instance>, Vec<zwl::Instance>) {
    use meshes::place::region::{regions, Want};
    use meshes::scenery::TileScenery;
    // Shrubs are left out of parity since the fifteenth pass (`without_sea_life`).
    const KINDS: [u8; 6] = [0, 2, 4, 34, 35, 36];
    let w = world();
    let mut grown = TileScenery::default();
    if key.level <= 1 {
        let ground = meshes::clutter::DesignGround::new(w, key.min_x(), key.min_y(), key.size());
        regions(key, w, &ground, Want::Instances, &mut grown);
        regions(key, w, &ground, Want::Clutter, &mut grown);
        meshes::place::climb::island_planting(key, w, &ground, &mut grown);
    }
    let at = |t: &zwl::Transform| (t.origin[0], t.origin[2]);
    let theirs_region = |i: &&zwl::Instance| KINDS.contains(&i.kind);
    let from_regions = |i: &zwl::Instance| {
        grown.instances.iter().any(|g| g.kind as u8 == i.kind && g.variant == i.variant && (g.transform.cols[3].x, g.transform.cols[3].z) == at(&i.transform))
    };
    let kept: Vec<zwl::Instance> = ours.iter().filter(|i| !from_regions(i)).cloned().collect();
    let near = |a: (f32, f32), b: (f32, f32)| (a.0 - b.0).abs() < 0.01 && (a.1 - b.1).abs() < 0.01;
    let matched = |i: &zwl::Instance| kept.iter().any(|k| k.kind == i.kind && k.variant == i.variant && near(at(&k.transform), at(&i.transform)));
    let (theirs_kept, theirs_grown): (Vec<zwl::Instance>, Vec<zwl::Instance>) = theirs.iter().cloned().partition(|i| !theirs_region(&i) || matched(i));
    for kind in KINDS {
        let (a, b) = (grown.instances.iter().filter(|g| g.kind as u8 == kind).count(), theirs_grown.iter().filter(|i| i.kind == kind).count());
        if a.max(b) >= 20 {
            let line = format!("tile {name} region kind {kind}: grew {a}, swift {b}");
            // A quarter, or twice a count's chance spread where a few dozen swing by more than that.
            if (a as f64 - b as f64).abs() > (b as f64 * 0.25).max(2.0 * (b as f64).sqrt()) {
                report.failures.push(line.clone());
            }
            report.lines.push(line);
        }
    }
    (kept, theirs_kept)
}

/// The placements without the trees and the towns, which came after the Swift builders went (spec `zephyr-world.md`):
/// the scattered broadleaves and conifers grow in the bake's woods, and the towns' rows, gardens, greens and
/// farmsteads stand where Swift's single row did.
fn without_towns_and_woods(instances: &[zwl::Instance]) -> Vec<zwl::Instance> {
    const TOWN: [u8; 6] = [1, 5, 8, 9, 27, 32];
    let w = world();
    let plan = meshes::place::town_plan::plan(w);
    let in_town = |x: f64, y: f64| {
        plan.occupied(x, y, 30.0) || meshes::place::town::in_town_core(w, x, y) || meshes::place::town::in_hamlet(w, x, y)
    };
    instances
        .iter()
        .filter(|i| {
            let (x, y) = (i.transform.origin[0] as f64, -i.transform.origin[2] as f64);
            !(matches!(i.kind, 0 | 2) || TOWN.contains(&i.kind) && in_town(x, y))
        })
        .cloned()
        .collect()
}

/// Fans and flags stand on whatever's drawn under them: their height may follow the road's pieces by this much.
const ON_THE_ROAD: [u8; 2] = [37, 41];
const FEET_TOLERANCE: f32 = 0.2;
const SCATTERED: [u8; 5] = [0, 1, 2, 3, 4];
const SCATTERED_TOLERANCE: f32 = 0.25;

fn transform_floats(t: &zwl::Transform) -> Vec<f32> {
    t.basis.iter().flatten().copied().chain(t.origin).collect()
}

#[test]
fn tiles_match_swift() {
    let theirs = raw(&golden("tiles"));
    let mut report = Report::new();
    let only: Option<Vec<String>> = std::env::var("PARITY_TILES").ok().map(|s| s.split(',').map(String::from).collect());
    for (_, payload) in &theirs {
        let Message::Tile(b) = decode(3, payload) else { unreachable!() };
        let key = tiles::TileKey::new(b.key.level as usize, b.key.x as i64, b.key.y as i64);
        let name = format!("{}:{}:{}", key.level, key.x, key.y);
        if only.as_ref().is_some_and(|o| !o.contains(&name)) {
            continue;
        }
        let started = std::time::Instant::now();
        let mine = link::tile(&tiles::build(key, world()));
        let elapsed = started.elapsed();
        let Message::Tile(a) = decode(3, &mine[5..]) else { unreachable!() };
        let same = mine[5..] == payload[..];
        // Road meshes diverge by design since junctions and road changes became pieces (spec `island-level.md`).
        report.result(format!("tile {name} terrain"), same, ground(&a.terrain, &b.terrain));
        let mut f = Floats::default();
        let outcome = mesh(&a.water, &b.water, &mut f).map(|_| f);
        report.result(format!("tile {name} water"), same, outcome);
        let (ours, theirs) = without_regions(key, &without_sea_life(&a.instances), &without_sea_life(&b.instances), &mut report, &name);
        let (ours, theirs) = (without_towns_and_woods(&ours), without_towns_and_woods(&theirs));
        let (ka, kb) = (by_kind(&ours), by_kind(&theirs));
        let kinds: std::collections::BTreeSet<u8> = ka.keys().chain(kb.keys()).copied().collect();
        for kind in kinds {
            let (ia, ib) = (ka.get(&kind).cloned().unwrap_or_default(), kb.get(&kind).cloned().unwrap_or_default());
            let outcome = if ia.len() != ib.len() {
                Err(format!("{} placed, swift {}", ia.len(), ib.len()))
            } else if ia.iter().zip(&ib).any(|(x, y)| x.variant != y.variant) {
                Err("variants differ".into())
            } else {
                let mut f = Floats::default();
                let mut worst_feet = 0.0f32;
                for (x, y) in ia.iter().zip(&ib) {
                    let (mut tx, mut ty) = (transform_floats(&x.transform), transform_floats(&y.transform));
                    // Spectators stand on the drawn road, which pieces reshape at junctions and road changes.
                    // Level 1 stands the scattered trees, shrubs and rocks on level 0's drawn ground since the island
                    // level, so a baked one has one height for both.
                    if SCATTERED.contains(&kind) && water_table(tx[10], ty[10]) {
                        (tx[10], ty[10]) = (0.0, 0.0);
                    }
                    if ON_THE_ROAD.contains(&kind) || (key.level == 1 && SCATTERED.contains(&kind)) {
                        worst_feet = worst_feet.max((tx[10] - ty[10]).abs());
                        (tx[10], ty[10]) = (0.0, 0.0);
                    }
                    f.add(&tx, &ty);
                }
                let feet = if ON_THE_ROAD.contains(&kind) { FEET_TOLERANCE } else { SCATTERED_TOLERANCE };
                if worst_feet > feet { Err(format!("feet {worst_feet} m off swift's")) } else { Ok(f) }
            };
            report.result(format!("tile {name} kind {kind}"), same, outcome);
        }
        if ours.len() == theirs.len() && ours.iter().zip(&theirs).any(|(x, y)| x.kind != y.kind) {
            report.result(format!("tile {name} placement order"), false, Err("kinds interleave differently".into()));
        }
        eprintln!("tile {name} built in {elapsed:.2?}");
    }
    report.finish("tiles");
}
