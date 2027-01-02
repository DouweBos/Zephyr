//! Renders a WorldLink recording, or the world built from the design, offscreen to a PNG, and prints the GPU's time.
//!
//!     ride-viewer <recording.zwl[.gz]> <out.png> [--size 1920x1080] [--gl] [--assets <world/assets>] [--standing s] [--sprint s]
//!                 [--atmosphere <file.zwl[.gz]>] [--light <name>] [--no-ground]
//!     ride-viewer --design <aeolia.json> --route <id> --km <n> <out.png>   (the world built here, no recording)
//!     ride-viewer --design <aeolia.json> <recording> <out.png>            (built world, the recording's camera and riders)
//!     ride-viewer --design <world/level/aeolia> ...                       (built from the baked level alone)
//!     ... --perf <rounds> --light midday,cloudy                           (each light's GPU frame time, `PERF` lines)

use std::path::PathBuf;
use std::time::Instant;

use viewer::{built, gpu, light};

struct Args {
    recording: Option<PathBuf>,
    design: Option<PathBuf>,
    route: Option<(String, f64)>,
    out: PathBuf,
    size: (u32, u32),
    gl: bool,
    /// Zephyr World's assets, to dress the scene with its trees and riders.
    assets: Option<PathBuf>,
    /// Every dressed rider held out of the saddle and sprinting by these, 0 to 1.
    pose: Option<(f32, f32)>,
    /// Fed after the recording, to lay an hour and weather over it.
    atmosphere: Option<PathBuf>,
    /// Named atmospheres (`light::PRESETS`): the first laid over the scene, or each in turn with `--perf`.
    lights: Vec<String>,
    /// Timing rounds of 20 frames per light, each frame timed alone by the GPU timer.
    perf: Option<usize>,
    ground: bool,
    near_kind: Option<(u8, Option<u8>, usize)>,
    crowd: bool,
    raise: f32,
    /// The drone camera over the rider: its height, 12 m out, at its 34° lens, its tree dissolve on.
    drone: Option<f32>,
    /// Seconds on the animations' clock, a camera put at map x, y, height looking at another, and a sequence of
    /// stills (`count`, seconds apart) written as `<out>-000.png` on.
    time: f32,
    look: Option<[f32; 6]>,
    sequence: Option<(usize, f32)>,
    /// Others dressed and posed round you on a --route view.
    riders: usize,
    /// The others all in one race bunch round you rather than a group and stragglers.
    bunch: bool,
    /// The app's high camera behind you on a --route view: 16 m back, 10 m up, its occluders dissolving.
    high: bool,
}

fn args() -> Result<Args, String> {
    let mut rest = std::env::args().skip(1);
    let (mut positional, mut size, mut gl, mut assets, mut pose) = (Vec::new(), (1920, 1080), false, None, None::<(f32, f32)>);
    let mut atmosphere = None;
    let (mut lights, mut perf) = (Vec::new(), None);
    let mut ground = true;
    let (mut near_kind, mut crowd) = (None, false);
    let mut raise = 0.0;
    let mut drone = None;
    let (mut time, mut look, mut sequence) = (0.0, None, None);
    let (mut design, mut route, mut km) = (None, None, 0.0);
    let mut riders = 0;
    let mut bunch = false;
    let mut high = false;
    while let Some(arg) = rest.next() {
        match arg.as_str() {
            "--size" => {
                let s = rest.next().ok_or("--size needs WxH")?;
                let (w, h) = s.split_once('x').ok_or("--size is WxH")?;
                size = (w.parse().map_err(|_| "bad width")?, h.parse().map_err(|_| "bad height")?);
            }
            "--gl" => gl = true,
            "--standing" | "--sprint" => {
                let v: f32 = rest.next().and_then(|v| v.parse().ok()).ok_or("--standing and --sprint need 0 to 1")?;
                let p = pose.get_or_insert((0.0, 0.0));
                if arg == "--standing" { p.0 = v } else { p.1 = v }
            }
            "--assets" => assets = Some(PathBuf::from(rest.next().ok_or("--assets needs a directory")?)),
            "--atmosphere" => atmosphere = Some(PathBuf::from(rest.next().ok_or("--atmosphere needs a file")?)),
            "--light" => lights = rest.next().ok_or("--light needs a name")?.split(',').map(String::from).collect(),
            "--perf" => perf = Some(rest.next().and_then(|v| v.parse().ok()).ok_or("--perf needs a number of rounds")?),
            "--no-ground" => ground = false,
            "--design" => design = Some(PathBuf::from(rest.next().ok_or("--design needs aeolia.json")?)),
            "--route" => route = Some(rest.next().ok_or("--route needs a route id")?),
            "--km" => km = rest.next().and_then(|v| v.parse().ok()).ok_or("--km needs kilometres")?,
            "--crowd" => crowd = true,
            "--bunch" => bunch = true,
            "--high" => high = true,
            "--riders" => riders = rest.next().and_then(|v| v.parse().ok()).ok_or("--riders needs a count")?,
            "--drone" => drone = Some(rest.next().and_then(|v| v.parse().ok()).ok_or("--drone needs metres")?),
            "--raise" => raise = rest.next().and_then(|v| v.parse().ok()).ok_or("--raise needs metres")?,
            "--time" => time = rest.next().and_then(|v| v.parse().ok()).ok_or("--time needs seconds")?,
            "--look" => {
                let v: Vec<f32> = rest.next().ok_or("--look needs x,y,h,x,y,h")?.split(',').filter_map(|v| v.trim().parse().ok()).collect();
                look = Some(<[f32; 6]>::try_from(v).map_err(|_| "--look is x,y,h,x,y,h in map metres")?);
            }
            "--sequence" => {
                let s = rest.next().ok_or("--sequence needs count,seconds")?;
                let (n, step) = s.split_once(',').ok_or("--sequence is count,seconds")?;
                sequence = Some((n.parse().map_err(|_| "bad count")?, step.parse().map_err(|_| "bad step")?));
            }
            "--near-kind" => {
                let s = rest.next().ok_or("--near-kind needs kind[/variant][:index]")?;
                let (k, i) = s.split_once(':').unwrap_or((&s, "0"));
                let (k, v) = k.split_once('/').map_or((k, None), |(k, v)| (k, Some(v)));
                let variant = v.map(|v| v.parse::<u8>().map_err(|_| "bad variant")).transpose()?;
                near_kind = Some((k.parse().map_err(|_| "bad kind")?, variant, i.parse().map_err(|_| "bad index")?));
            }
            _ => positional.push(PathBuf::from(arg)),
        }
    }
    let usage = "usage: ride-viewer [--design <aeolia.json> [--route <id> --km <n>]] [<recording.zwl[.gz]>] <out.png> [--size WxH] [--gl] [--atmosphere <file>] [--light <name>[,<name>]] [--perf <rounds>] [--no-ground] [--near-kind k[/variant][:n]] [--crowd] [--raise m] [--drone m] [--time s] [--look x,y,h,x,y,h] [--sequence n,s] [--riders n [--bunch]] [--high]";
    let route = route.map(|r| (r, km));
    let (recording, out) = match (positional.len(), route.is_some() && design.is_some()) {
        (1, true) => (None, positional.remove(0)),
        (2, _) => (Some(positional.remove(0)), positional.remove(0)),
        _ => return Err(usage.into()),
    };
    for l in &lights {
        light::atmosphere(l)?;
    }
    Ok(Args { recording, design, route, out, size, gl, assets, pose, atmosphere, lights, perf, ground, near_kind, crowd, raise, drone, time, look, sequence, riders, bunch, high })
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    env_logger::init();
    let args = args()?;
    // --gl takes the GL backend, the one WebGL2 browsers get, to check a frame draws without WebGPU-only features.
    let gpu = gpu::Gpu::new(args.gl)?;
    let (device, queue) = (&gpu.device, &gpu.queue);
    eprintln!("{:?}", gpu.backend);

    let started = Instant::now();
    let recorded = args.recording.as_ref().map(|p| zwl::read_recording(p)).transpose()?;
    let world = args.design.as_ref().map(|d| built::world(d)).transpose()?;
    // The gate the camera looks into, if it's near one: its far side is built too, for its window.
    let mut way = None;
    let mut spot = None;
    let bytes = match &world {
        None => recorded.clone().ok_or("no recording")?,
        Some(w) => {
            match (&args.route, &recorded) {
                (Some((id, km)), None) => {
                    let at = built::position(&w, id, *km)?;
                    spot = Some(at);
                    // A --look camera streams the tiles round itself, to look anywhere on the island.
                    let (x, y) = args.look.map_or((at.0, at.1), |l| (l[0] as f64, l[1] as f64));
                    let mut keys = built::wanted(&w, x, y);
                    // The chase camera trails the rider, so it may still face a gate the rider has just passed.
                    let (bx, by) = if args.look.is_some() { (x, y) } else { let b = built::position(&w, id, (*km - 0.015).max(0.0))?; (b.0, b.1) };
                    way = meshes::place::portals::facing(&meshes::place::portals::ways(w), bx, by, ride_core::gates::REACH_M);
                    if let Some(way) = &way {
                        let far: Vec<_> = built::wanted(&w, way.out.x, way.out.y).into_iter().filter(|k| !keys.contains(k)).collect();
                        keys.extend(far);
                    }
                    let mut bytes = built::stream(&w, &keys);
                    bytes.extend(built::chase_frame(at));
                    bytes
                }
                (_, Some(recorded)) => {
                    let mut bytes = built::stream(&w, &built::recording_tiles(recorded));
                    bytes.extend(built::without_world(recorded));
                    bytes
                }
                _ => return Err("--design needs a recording or --route".into()),
            }
        }
    };
    let mut reader = zwl::Reader::new();
    reader.feed(&bytes);
    if let Some(path) = &args.atmosphere {
        reader.feed(&zwl::read_recording(path)?);
    }
    let mut scene = render::Scene::default();
    scene.pose_override = args.pose;
    if let Some(w) = &world {
        scene.tunnels = ride_core::tunnels::bores(w);
    }
    if let Some(dir) = &args.assets {
        scene.set_assets(device, queue, assets::Library::from_dir(dir));
    }
    let mut count = 0;
    let mut placed = Vec::new();
    while let Some(message) = reader.next() {
        let message = message?;
        if let (Some(_), zwl::Message::Tile(t)) = (args.near_kind, &message) {
            placed.extend(t.instances.iter().cloned());
        }
        scene.apply(device, queue, message);
        count += 1;
    }
    // The --high and --drone cameras frame the route's spot, riders or none: only riders set the scene's focus.
    if let Some(at) = spot {
        scene.focus = built::ground(at);
    }
    if let (Some(w), Some((id, km)), true) = (&world, &args.route, args.riders > 0) {
        viewer::riders::add(&mut scene, device, queue, w, id, *km, args.riders, args.bunch)?;
    }
    if let (Some(w), Some((id, km)), true, None) = (&world, &args.route, args.crowd, args.near_kind) {
        let n = viewer::riders::fans(&mut scene, w, id, *km)?;
        eprintln!("{n} fans along the road");
    }
    eprintln!(
        "{count} messages, {} tiles, {} models in {:.2?}",
        scene.tiles.len(),
        scene.models.len(),
        started.elapsed()
    );

    // --near-kind 38[:n]: the camera 14 m from the nth placement of that scenery kind (life's included), to look at it.
    if let Some((kind, variant, index)) = args.near_kind {
        let mut keys: Vec<_> = scene.tiles.keys().copied().collect();
        keys.sort_by_key(|k| (std::cmp::Reverse(k.level), k.x, k.y));
        // Every placement of the kind, life's and the tiles' own, nearest the rider first.
        let mut spots: Vec<glam::Vec3> = keys
            .iter()
            .flat_map(|k| scene.tiles[k].life.iter())
            .chain(placed.iter())
            .filter(|i| i.kind == kind && variant.is_none_or(|v| i.variant == v))
            .map(|i| glam::Mat4::from_cols_array_2d(&i.transform.to_cols()).w_axis.truncate())
            .collect();
        spots.sort_by(|a, b| a.distance(scene.focus).total_cmp(&b.distance(scene.focus)));
        if let Some(&at) = spots.get(index) {
            let eye = at + glam::Vec3::new(10.0, 4.0, 10.0);
            let back = (eye - at - glam::Vec3::Y).normalize();
            let right = glam::Vec3::Y.cross(back).normalize();
            let up = back.cross(right);
            scene.camera.transform = glam::Mat4::from_cols(right.extend(0.0), up.extend(0.0), back.extend(0.0), eye.extend(1.0));
            eprintln!("looking at {kind} {index} of {} at {at}", spots.len());
            if args.crowd {
                add_crowd(&mut scene, keys[0], at);
            }
        }
    }
    // --raise <m>: the camera that much higher, tipped down to keep the rider in view, to look out over the land.
    if args.raise != 0.0 {
        let t = scene.camera.transform;
        let eye = t.w_axis.truncate() + glam::Vec3::Y * args.raise;
        let ahead = -t.z_axis.truncate() * glam::Vec3::new(1.0, 0.0, 1.0);
        let at = scene.focus + ahead.normalize_or_zero() * args.raise * 2.0;
        let back = (eye - at).normalize();
        let right = glam::Vec3::Y.cross(back).normalize();
        scene.camera.transform = glam::Mat4::from_cols(right.extend(0.0), back.cross(right).extend(0.0), back.extend(0.0), eye.extend(1.0));
    }
    if let Some(height) = args.drone {
        let at = scene.focus + glam::Vec3::Y;
        let eye = scene.focus + glam::Vec3::new(8.5, height, 8.5);
        scene.camera.transform = glam::camera::rh::view::look_at_mat4(eye, at, glam::Vec3::Y).inverse();
        scene.camera.field_of_view = 34.0;
        scene.view = 3;
    }
    if let (Some(w), Some((id, km)), true) = (&world, &args.route, args.high) {
        let p = w.route(id).ok_or_else(|| format!("no route {id}"))?.position(km * 1000.0);
        let ahead = glam::Vec3::new(p.heading.cos() as f32, 0.0, -(p.heading.sin() as f32));
        let at = scene.focus;
        let eye = at - ahead * 16.0 + glam::Vec3::Y * 10.0;
        scene.camera.transform = glam::camera::rh::view::look_at_mat4(eye, at + ahead * 12.0, glam::Vec3::Y).inverse();
        scene.camera.field_of_view = 56.0;
        scene.view = 4;
    }
    if let Some([x, y, h, tx, ty, th]) = args.look {
        let (eye, at) = (glam::Vec3::new(x, h, -y), glam::Vec3::new(tx, th, -ty));
        scene.camera.transform = glam::camera::rh::view::look_at_mat4(eye, at, glam::Vec3::Y).inverse();
    }
    // As the app does, the gate is the one the camera faces; the window opens only if its far side was built.
    let eye = scene.camera.transform.w_axis;
    let seen = world.as_ref().and_then(|w| meshes::place::portals::facing(&meshes::place::portals::ways(w), eye.x as f64, -eye.z as f64, ride_core::gates::REACH_M));
    scene.portal = seen.map(|s| ride_core::gates::portal(&s, way.as_ref().is_some_and(|w| (w.out.x, w.out.y) == (s.out.x, s.out.y))));
    if let Some(first) = args.lights.first() {
        scene.apply(device, queue, zwl::Message::Atmosphere(light::atmosphere(first)?));
    }
    let mut renderer = gpu.renderer();
    renderer.ground_cover = args.ground;
    let target = gpu.target(args.size);
    let view = target.create_view(&Default::default());
    if let Some(rounds) = args.perf {
        return perf(&gpu, &mut renderer, &mut scene, &target, &view, &args, rounds);
    }
    // Each still settles the temporal resolve over a few frames running up to its time.
    let settle = |renderer: &mut render::Renderer, seconds: f32| {
        renderer.set_frame(((seconds * 60.0) as u64).saturating_sub(12));
        for _ in 0..12 {
            renderer.render(device, queue, &scene, &view, args.size);
        }
        gpu.wait();
    };
    if let Some((count, step)) = args.sequence {
        let stem = args.out.with_extension("");
        for k in 0..count {
            settle(&mut renderer, args.time + k as f32 * step);
            let path = format!("{}-{k:03}.png", stem.display());
            gpu.read_back(&target, args.size)?.save(&path)?;
        }
        eprintln!("wrote {count} stills from {}", stem.display());
        return Ok(());
    }
    if args.time > 0.0 {
        settle(&mut renderer, args.time);
    }
    // The first frame compiles pipelines; time the second. The temporal resolve settles over the jitter's cycle.
    renderer.render(device, queue, &scene, &view, args.size);
    gpu.wait();
    let frame = Instant::now();
    renderer.render(device, queue, &scene, &view, args.size);
    gpu.wait();
    eprintln!("frame {:.2?} (cpu + gpu, unpipelined)", frame.elapsed());
    // Back to back, as a frame loop runs them, so the CPU and GPU overlap.
    let run = Instant::now();
    let frames: u32 = std::env::var("RIDE_FRAMES").ok().and_then(|f| f.parse().ok()).unwrap_or(60);
    let mut cpu = std::time::Duration::ZERO;
    for _ in 0..frames {
        let t = Instant::now();
        renderer.render(device, queue, &scene, &view, args.size);
        cpu += t.elapsed();
    }
    gpu.wait();
    eprintln!("frame {:.2?} pipelined, {:.2?} of it on the cpu (mean of {frames})", run.elapsed() / frames, cpu / frames);
    if renderer.timer.is_some() {
        // A few frames' passes, timed alone, so the numbers are the GPU's own.
        let mut sums: Vec<(&str, f32)> = Vec::new();
        render::stats::laps();
        let mut laps: Vec<(&str, f32)> = Vec::new();
        for _ in 0..20 {
            renderer.render(device, queue, &scene, &view, args.size);
            for (label, ms) in render::stats::laps() {
                match laps.iter_mut().find(|s| s.0 == label) {
                    Some(s) => s.1 += ms,
                    None => laps.push((label, ms)),
                }
            }
            for (label, ms) in renderer.timer.as_ref().unwrap().read(device) {
                match sums.iter_mut().find(|s| s.0 == label) {
                    Some(s) => s.1 += ms,
                    None => sums.push((label, ms)),
                }
            }
        }
        let frame = sums.iter().find(|s| s.0 == render::timer::FRAME).map_or(0.0, |s| s.1 / 20.0);
        sums.retain(|s| s.0 != render::timer::FRAME);
        let total: f32 = sums.iter().map(|s| s.1).sum::<f32>() / 20.0;
        let passes: Vec<String> = sums.iter().map(|(l, ms)| format!("{l} {:.2}", ms / 20.0)).collect();
        eprintln!("gpu {total:.2} ms: {}", passes.join(", "));
        eprintln!("gpu frame {frame:.2} ms, first pass's start to last pass's end");
        let cpu: Vec<String> = laps.iter().filter(|l| l.1 / 20.0 >= 0.05).map(|(l, ms)| format!("{l} {:.2}", ms / 20.0)).collect();
        eprintln!("cpu {:.2} ms: {}", laps.iter().map(|l| l.1).sum::<f32>() / 20.0, cpu.join(", "));
        for (part, c) in render::stats::take() {
            eprintln!("draws {part}: {} calls, {} instances, {:.1}k triangles", c.draws, c.instances, c.triangles as f32 / 1000.0);
        }
    }

    let image = gpu.read_back(&target, args.size)?;
    image.save(&args.out)?;
    eprintln!("wrote {}", args.out.display());
    Ok(())
}

/// Each light's GPU frame time: settled over 90 frames, then `rounds` rounds of 20 frames each timed alone, a
/// round's median taken; prints `PERF <light> <median of rounds> <fastest round> <slowest round> <median frame span>
/// <median cpu ms> <slowest frame span>` (the passes' sum, which counts their overlap on the GPU, then the first pass's
/// start to the last's end, the CPU's time encoding a frame, and the longest span of any timed frame) and writes each
/// light's still beside `out` (`<out>-<light>.png`).
fn perf(
    gpu: &gpu::Gpu,
    renderer: &mut render::Renderer,
    scene: &mut render::Scene,
    target: &wgpu::Texture,
    view: &wgpu::TextureView,
    args: &Args,
    rounds: usize,
) -> Result<(), Box<dyn std::error::Error>> {
    if renderer.timer.is_none() {
        return Err("this GPU has no timestamp queries".into());
    }
    let lights = if args.lights.is_empty() { vec!["sent".to_string()] } else { args.lights.clone() };
    for name in &lights {
        if name != "sent" {
            scene.apply(&gpu.device, &gpu.queue, zwl::Message::Atmosphere(light::atmosphere(name)?));
        }
        for _ in 0..90 {
            renderer.render(&gpu.device, &gpu.queue, scene, view, args.size);
        }
        gpu.wait();
        let (mut medians, mut spans, mut cpus, mut worst) = (Vec::new(), Vec::new(), Vec::new(), 0.0f32);
        for _ in 0..rounds.max(1) {
            std::thread::sleep(std::time::Duration::from_millis(150));
            let timed: Vec<_> = (0..20).filter_map(|_| gpu.timed_frame(renderer, scene, view, args.size)).collect();
            let mut ms: Vec<f32> = timed.iter().map(|t| t.0).collect();
            let mut span: Vec<f32> = timed.iter().filter_map(|t| t.1.iter().find(|p| p.0 == render::timer::FRAME).map(|p| p.1)).collect();
            let mut cpu: Vec<f32> = timed.iter().map(|t| t.2).collect();
            worst = span.iter().fold(worst, |w, &s| w.max(s));
            medians.push(gpu::median(&mut ms));
            spans.push(gpu::median(&mut span));
            cpus.push(gpu::median(&mut cpu));
        }
        let (fastest, slowest) = medians.iter().fold((f32::MAX, 0.0f32), |(a, b), &m| (a.min(m), b.max(m)));
        let (median, span, cpu) = (gpu::median(&mut medians), gpu::median(&mut spans), gpu::median(&mut cpus));
        println!("PERF {name} {median:.2} {fastest:.2} {slowest:.2} {span:.2} {cpu:.2} {worst:.2}");
        let stem = args.out.with_extension("");
        let out = PathBuf::from(format!("{}-{name}.png", stem.display()));
        gpu.read_back(target, args.size)?.save(&out)?;
    }
    Ok(())
}

/// --crowd: every build of fan in every gesture in rows at `at`, facing the camera, with a flag and bunting behind.
fn add_crowd(scene: &mut render::Scene, key: zwl::TileKey, at: glam::Vec3) {
    let facing = glam::Mat3::from_rotation_y(std::f32::consts::FRAC_PI_4 + std::f32::consts::PI);
    let basis = [facing.x_axis.to_array(), facing.y_axis.to_array(), facing.z_axis.to_array()];
    let place = |kind, variant, x: f32, z: f32| {
        let o = at + facing * glam::Vec3::new(x, 0.0, z);
        zwl::Instance { kind, variant, transform: zwl::Transform { basis, origin: o.to_array() } }
    };
    let Some(tile) = scene.tiles.get_mut(&key) else { return };
    let life = std::sync::Arc::make_mut(&mut tile.life);
    for pose in 0..9u8 {
        for build in 0..8u8 {
            life.push(place(37, pose * 8 + build, (build as f32 - 3.5) * 0.9, pose as f32 * 1.3 - 4.0));
        }
    }
    life.push(place(41, 2, -5.0, 8.0));
    life.push(place(42, 0, 5.0, 8.0));
}
