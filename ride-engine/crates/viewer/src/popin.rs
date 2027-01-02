//! Rides a route at speed through the engine's own world stream, as the app does, and reports the distance at which
//! each piece of scenery first comes in (streamed, built and within its layer's reach, in view): large scenery
//! (`--large`, 2.5 m) must come in no nearer than `--min` (400 m), landmarks (the windmills, lighthouse, church towers,
//! chapels, forts, summit masts and the like) no nearer than `--landmarks` (2000 m), and no tile's placement may
//! overhang the box its scenery is culled by. It also times the CPU's part of every frame (the world stream, the
//! ground cover and encoding the frame) and lists the slowest: none may pass `--cpu-max` (16 ms). `--cuts <s>`
//! swaps the camera every s seconds between the chase camera and one high above the road behind, as a camera change
//! or a gate's cut does. Exits 3 when anything fails.
//!
//!     ride-popin --route <id> --from <km> --to <km> [--speed 16] [--min 400] [--landmarks 2000] [--large 2.5]
//!                [--cpu-max 16] [--cuts <s>] [--size 480x270] [--level <dir>] [--design <aeolia.json>]
//!                [--assets <world/assets>]

use std::collections::HashMap;
use std::path::PathBuf;
use std::time::{Duration, Instant};

use glam::{Mat4, Vec3};
use render::census::{Seen, Source};

/// Whether a placement is one a rider steers by (`meshes::tiles::is_landmark`), drawn far off as its far model.
fn landmark((kind, variant): (u8, u8)) -> bool {
    meshes::scenery::SceneryKind::from_raw(kind).is_some_and(|k| meshes::tiles::is_landmark(k, variant))
}
/// How often the census is taken, frames: 0.1 s, a metre or two at speed.
const EVERY: u64 = 6;

struct Args {
    route: String,
    from: f64,
    to: f64,
    speed: f64,
    min: f32,
    landmarks: f32,
    large: f32,
    cpu_max: f32,
    cuts: Option<f64>,
    size: (u32, u32),
    level: Option<PathBuf>,
    design: PathBuf,
    assets: PathBuf,
}

fn args() -> Result<Args, String> {
    let repo = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../..");
    let mut a = Args {
        route: String::new(),
        from: 0.0,
        to: 2.0,
        speed: 16.0,
        min: 400.0,
        landmarks: 2000.0,
        large: 2.5,
        cpu_max: 16.0,
        cuts: None,
        size: (480, 270),
        level: Some(repo.join("world/level/aeolia")),
        design: repo.join("Packages/ZephyrKit/Sources/ZephyrKit/Resources/Aeolia/aeolia.json"),
        assets: repo.join("world/assets"),
    };
    let mut rest = std::env::args().skip(1);
    while let Some(arg) = rest.next() {
        let mut value = || rest.next().ok_or(format!("{arg} needs a value"));
        let number = |v: String| v.parse::<f64>().map_err(|e| format!("{v}: {e}"));
        match arg.as_str() {
            "--route" => a.route = value()?,
            "--from" => a.from = number(value()?)?,
            "--to" => a.to = number(value()?)?,
            "--speed" => a.speed = number(value()?)?,
            "--min" => a.min = number(value()?)? as f32,
            "--large" => a.large = number(value()?)? as f32,
            "--landmarks" => a.landmarks = number(value()?)? as f32,
            "--cpu-max" => a.cpu_max = number(value()?)? as f32,
            "--cuts" => a.cuts = Some(number(value()?)?),
            "--size" => {
                let v = value()?;
                let (w, h) = v.split_once('x').ok_or("--size is WxH")?;
                a.size = (w.parse().map_err(|_| "--size is WxH")?, h.parse().map_err(|_| "--size is WxH")?);
            }
            "--level" => a.level = Some(PathBuf::from(value()?)),
            "--no-level" => a.level = None,
            "--design" => a.design = PathBuf::from(value()?),
            "--assets" => a.assets = PathBuf::from(value()?),
            _ => return Err(format!("unknown {arg}")),
        }
    }
    if a.route.is_empty() {
        return Err("usage: ride-popin --route <id> --from <km> --to <km> [--speed m/s] [--min m] [--large m]".into());
    }
    Ok(a)
}

/// A placement's identity across frames: where it comes from and where it stands, to half a metre.
type Key = (bool, i32, i32);

fn key(s: &Seen) -> Key {
    let tile = matches!(s.source, Source::Tile | Source::TileTree);
    (tile, (s.at.x * 2.0).round() as i32, (s.at.z * 2.0).round() as i32)
}

struct Event {
    seen: Seen,
    distance: f32,
    at_m: f64,
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    env_logger::init();
    let a = args()?;
    let instance = wgpu::Instance::default();
    let mut engine = pollster::block_on(ride_core::Engine::new(&instance, None, a.size))?;
    engine.scene.set_assets(&engine.device, &engine.queue, assets::Library::from_dir(&a.assets));
    let climbs = a.design.parent().and_then(|p| p.parent()).map(|p| p.join("Climbs")).ok_or("no Climbs folder")?;
    engine.build_world(ride_core::world_source::WorldSource { design: a.design.clone(), climbs, islands: vec![], level: a.level.clone(), streamed: None });
    let texture = engine.device.create_texture(&wgpu::TextureDescriptor {
        label: Some("popin"),
        size: wgpu::Extent3d { width: a.size.0, height: a.size.1, depth_or_array_layers: 1 },
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format: engine.renderer.format,
        usage: wgpu::TextureUsages::RENDER_ATTACHMENT,
        view_formats: &[],
        texture_binding_view_dimension: None,
    });
    let view = texture.create_view(&Default::default());
    let started = Instant::now();
    let world = loop {
        engine.pump_world();
        if let Some(e) = engine.world.as_ref().and_then(|s| s.error.clone()) {
            return Err(e.into());
        }
        if let Some(w) = engine.world.as_ref().and_then(|s| s.world().cloned()) {
            break w;
        }
        std::thread::sleep(Duration::from_millis(20));
    };
    let route = world.route(&a.route).ok_or_else(|| format!("no route {}", a.route))?;
    // The far side of a gate streams in ahead of it, as the app's poser asks (`Poser::through_gates`).
    engine.poser = Some(ride_core::live::pose::Poser::new(&[]));
    let place = |engine: &mut ride_core::Engine, m: f64| {
        let spacing = world::route::SPACING;
        let beyond = route.gate_between(m - spacing - 40.0, m + ride_core::live::pose::GATE_PREFETCH_M).map(|g| {
            let p = route.position(g + spacing);
            (p.x, p.y)
        });
        if let Some(poser) = engine.poser.as_mut() {
            poser.beyond = beyond;
        }
        let p = route.position(m);
        let t = m / a.speed;
        let high = a.cuts.is_some_and(|every| (t / every).floor() as i64 % 2 == 1);
        let (back, rise) = if high { (90.0, 60.0) } else { (7.0, 2.6) };
        engine.feed(&viewer::built::camera_frame((p.x, p.y, p.elevation_m, p.heading), back, rise));
    };
    // The CPU's part of a frame: the stream's and the ground cover's work, then encoding and submitting the frame.
    // Wall time, and this thread's own CPU time, which another process taking the cores doesn't stretch.
    let frame = |engine: &mut ride_core::Engine| -> (f32, f32, f32, Vec<(&'static str, f32)>) {
        let (started, own) = (Instant::now(), thread_cpu_ms());
        render::stats::laps();
        engine.pump_world();
        let pumped = started.elapsed();
        engine.renderer.render(&engine.device, &engine.queue, &engine.scene, &view, a.size);
        let rendered = started.elapsed();
        let own = thread_cpu_ms() - own;
        let _ = engine.device.poll(wgpu::PollType::wait_indefinitely());
        (pumped.as_secs_f32() * 1000.0, (rendered - pumped).as_secs_f32() * 1000.0, own, render::stats::laps())
    };
    // As behind the app's loading card: everything round the start in, the ground cover built.
    place(&mut engine, a.from * 1000.0);
    while engine.world_progress() < 1.0 {
        frame(&mut engine);
    }
    for _ in 0..30 {
        frame(&mut engine);
    }
    eprintln!("world and start in after {:.1?}", started.elapsed());
    let mut over: HashMap<(u8, u8), (usize, f32)> = HashMap::new();
    for (model, past) in engine.renderer.overhangs(&engine.scene) {
        let e = over.entry(model).or_default();
        e.0 += 1;
        e.1 = e.1.max(past);
    }
    let mut over: Vec<_> = over.into_iter().collect();
    over.sort_by(|a, b| b.1.1.total_cmp(&a.1.1));
    for (model, (count, past)) in over.iter().take(25) {
        println!("overhang {model:?} x{count}: up to {past:.1} m past its tile's box");
    }
    let overhung = over.len();
    if std::env::var("POPIN_OVERHANG_ONLY").is_ok() {
        std::process::exit(if overhung > 0 { 3 } else { 0 });
    }

    let census = |engine: &ride_core::Engine| {
        let eye = engine.scene.camera.transform.w_axis.truncate();
        let mut now: HashMap<Key, Seen> = HashMap::new();
        engine.renderer.census(&engine.scene, eye, &mut |s| {
            now.insert(key(&s), s);
        });
        now
    };
    let mut present = census(&engine);
    let (mut appeared, mut vanished) = (Vec::<Event>::new(), Vec::<Event>::new());
    let ride = Instant::now();
    let tick = Duration::from_secs_f64(1.0 / 60.0);
    let mut n = 0u64;
    let mut rss_peak = 0u64;
    let mut cpu: Vec<Cpu> = Vec::new();
    loop {
        let t = ride.elapsed().as_secs_f64();
        let m = a.from * 1000.0 + a.speed * t;
        if m > a.to * 1000.0 {
            break;
        }
        place(&mut engine, m);
        let (pump, encode, own, laps) = frame(&mut engine);
        cpu.push(Cpu { pump, encode, own, at_m: m, laps });
        n += 1;
        if n % EVERY == 0 {
            let camera = engine.scene.camera;
            let eye = camera.transform.w_axis.truncate();
            let aspect = a.size.0 as f32 / a.size.1 as f32;
            let clip = glam::camera::rh::proj::directx::perspective_infinite_reverse(camera.field_of_view.to_radians(), aspect, 0.15)
                * camera.transform.inverse();
            let in_view = |s: &Seen| in_view(clip, s.at + Vec3::Y * s.size.min(12.0) * 0.5);
            let now = census(&engine);
            for (k, s) in &now {
                if !present.contains_key(k) && in_view(s) {
                    appeared.push(Event { seen: *s, distance: s.at.distance(eye), at_m: m });
                }
            }
            for (k, s) in &present {
                if !now.contains_key(k) && in_view(s) {
                    vanished.push(Event { seen: *s, distance: s.at.distance(eye), at_m: m });
                }
            }
            present = now;
        }
        if n % 120 == 0 {
            rss_peak = rss_peak.max(rss_bytes());
        }
        if let Some(rest) = (ride + tick.mul_f64(n as f64)).checked_duration_since(Instant::now()) {
            std::thread::sleep(rest);
        }
    }
    let fps = n as f64 / ride.elapsed().as_secs_f64();
    let report = |label: &str, events: &[Event]| -> usize {
        let large: Vec<&Event> = events.iter().filter(|e| e.seen.size >= a.large).collect();
        let small: Vec<&Event> = events.iter().filter(|e| e.seen.size < a.large).collect();
        let nearest = |list: &[&Event]| list.iter().map(|e| e.distance).fold(f32::INFINITY, f32::min);
        let near: Vec<&&Event> = large.iter().filter(|e| e.distance < a.min).collect();
        println!(
            "{label}: large {} (nearest {:.0} m, {} under {:.0} m), small {} (nearest {:.0} m)",
            large.len(),
            nearest(&large),
            near.len(),
            a.min,
            small.len(),
            nearest(&small)
        );
        let mut by: HashMap<(Source, (u8, u8)), (usize, f32, f32, f64)> = HashMap::new();
        for e in &near {
            let entry = by.entry((e.seen.source, e.seen.model)).or_insert((0, f32::INFINITY, 0.0, 0.0));
            entry.0 += 1;
            if e.distance < entry.1 {
                (entry.1, entry.2, entry.3) = (e.distance, e.seen.size, e.at_m);
            }
        }
        let mut rows: Vec<_> = by.into_iter().collect();
        rows.sort_by(|a, b| a.1.1.total_cmp(&b.1.1));
        for ((source, model), (count, distance, size, at_m)) in rows.iter().take(20) {
            println!("  {source:?} {model:?} x{count}: nearest {distance:.0} m ({size:.1} m big, at {:.2} km)", at_m / 1000.0);
        }
        near.len()
    };
    println!("POPIN {} {:.2}-{:.2} km at {:.0} m/s, {fps:.0} fps, peak rss {:.1} GB", a.route, a.from, a.to, a.speed, rss_peak as f64 / 1e9);
    let bad = report("appeared", &appeared) + report("vanished", &vanished) + overhung;
    // Landmarks come in as far models from a long way off, whatever their size.
    let marks: Vec<&Event> = appeared.iter().filter(|e| e.seen.source == Source::Tile && landmark(e.seen.model)).collect();
    let near_marks: Vec<&&Event> = marks.iter().filter(|e| e.distance < a.landmarks).collect();
    println!("landmarks: {} came in (nearest {:.0} m, {} under {:.0} m)", marks.len(), marks.iter().map(|e| e.distance).fold(f32::INFINITY, f32::min), near_marks.len(), a.landmarks);
    for e in near_marks.iter().take(10) {
        println!("  {:?} at {:.0} m ({:.2} km)", e.seen.model, e.distance, e.at_m / 1000.0);
    }
    let total: Vec<f32> = cpu.iter().map(|c| c.own).collect();
    let mut sorted = total.clone();
    sorted.sort_by(f32::total_cmp);
    let pick = |q: f32| sorted.get(((sorted.len() as f32 - 1.0) * q) as usize).copied().unwrap_or(0.0);
    let mean = |f: fn(&Cpu) -> f32| cpu.iter().map(f).sum::<f32>() / cpu.len().max(1) as f32;
    let spikes = total.iter().filter(|&&t| t > a.cpu_max).count();
    println!(
        "cpu (this thread's own time): median {:.2} ms, p99 {:.2}, max {:.2} (wall: stream {:.2}, frame {:.2} mean); {} frames over 8.3 ms, {spikes} over {:.0} ms",
        pick(0.5),
        pick(0.99),
        pick(1.0),
        mean(|c| c.pump),
        mean(|c| c.encode),
        total.iter().filter(|&&t| t > 8.3).count(),
        a.cpu_max
    );
    let mut worst: Vec<&Cpu> = cpu.iter().collect();
    worst.sort_by(|x, y| y.own.total_cmp(&x.own));
    for c in worst.iter().take(8) {
        let laps: Vec<String> = c.laps.iter().filter(|l| l.1 >= 0.5).map(|(l, ms)| format!("{l} {ms:.1}")).collect();
        println!("  {:.2} ms at {:.3} km (wall: stream {:.2}, frame {:.2}: {})", c.own, c.at_m / 1000.0, c.pump, c.encode, laps.join(", "));
    }
    let bad = bad + near_marks.len() + spikes;
    std::process::exit(if bad > 0 { 3 } else { 0 });
}

struct Cpu {
    pump: f32,
    encode: f32,
    own: f32,
    at_m: f64,
    laps: Vec<(&'static str, f32)>,
}

/// This thread's CPU time, milliseconds.
fn thread_cpu_ms() -> f32 {
    #[repr(C)]
    struct Timespec {
        sec: i64,
        nsec: i64,
    }
    unsafe extern "C" {
        fn clock_gettime(clock: i32, tp: *mut Timespec) -> i32;
    }
    const THREAD_CPUTIME: i32 = if cfg!(target_os = "macos") { 16 } else { 3 };
    let mut t = Timespec { sec: 0, nsec: 0 };
    // SAFETY: clock_gettime writes a timespec into `t` and reads nothing else.
    unsafe { clock_gettime(THREAD_CPUTIME, &mut t) };
    t.sec as f32 * 1000.0 + t.nsec as f32 / 1e6
}

fn in_view(clip: Mat4, p: Vec3) -> bool {
    let c = clip * p.extend(1.0);
    c.w > 0.0 && c.x.abs() <= c.w * 1.05 && c.y.abs() <= c.w * 1.05
}

/// This process's resident memory.
fn rss_bytes() -> u64 {
    let pid = std::process::id().to_string();
    std::process::Command::new("ps")
        .args(["-o", "rss=", "-p", &pid])
        .output()
        .ok()
        .and_then(|o| String::from_utf8_lossy(&o.stdout).trim().parse::<u64>().ok())
        .map_or(0, |kb| kb * 1024)
}
