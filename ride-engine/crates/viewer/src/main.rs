//! Renders a WorldLink recording offscreen to a PNG, as Zephyr World's `--replay --shot` does in Godot.
//!
//!     ride-viewer <recording.zwl[.gz]> <out.png> [--size 1920x1080] [--gl] [--assets <world/assets>] [--standing s] [--sprint s]
//!                 [--atmosphere <file.zwl[.gz]>] [--no-ground]
//!     ride-viewer --design <aeolia.json> --route <id> --km <n> <out.png>   (the world built here, no recording)
//!     ride-viewer --design <aeolia.json> <recording> <out.png>            (built world, the recording's camera and riders)

use std::path::PathBuf;
use std::time::Instant;

mod built;

const FORMAT: wgpu::TextureFormat = wgpu::TextureFormat::Rgba8UnormSrgb;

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
    /// Fed after the recording, as Godot's --atmosphere= lays an hour and weather over a replay.
    atmosphere: Option<PathBuf>,
    ground: bool,
    near_kind: Option<(u8, Option<u8>, usize)>,
    crowd: bool,
    raise: f32,
}

fn args() -> Result<Args, String> {
    let mut rest = std::env::args().skip(1);
    let (mut positional, mut size, mut gl, mut assets, mut pose) = (Vec::new(), (1920, 1080), false, None, None::<(f32, f32)>);
    let mut atmosphere = None;
    let mut ground = true;
    let (mut near_kind, mut crowd) = (None, false);
    let mut raise = 0.0;
    let (mut design, mut route, mut km) = (None, None, 0.0);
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
            "--no-ground" => ground = false,
            "--design" => design = Some(PathBuf::from(rest.next().ok_or("--design needs aeolia.json")?)),
            "--route" => route = Some(rest.next().ok_or("--route needs a route id")?),
            "--km" => km = rest.next().and_then(|v| v.parse().ok()).ok_or("--km needs kilometres")?,
            "--crowd" => crowd = true,
            "--raise" => raise = rest.next().and_then(|v| v.parse().ok()).ok_or("--raise needs metres")?,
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
    let usage = "usage: ride-viewer [--design <aeolia.json> [--route <id> --km <n>]] [<recording.zwl[.gz]>] <out.png> [--size WxH] [--gl] [--atmosphere <file>] [--no-ground] [--near-kind k[/variant][:n]] [--crowd] [--raise m]";
    let route = route.map(|r| (r, km));
    let (recording, out) = match (positional.len(), route.is_some() && design.is_some()) {
        (1, true) => (None, positional.remove(0)),
        (2, _) => (Some(positional.remove(0)), positional.remove(0)),
        _ => return Err(usage.into()),
    };
    Ok(Args { recording, design, route, out, size, gl, assets, pose, atmosphere, ground, near_kind, crowd, raise })
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    env_logger::init();
    let args = args()?;
    // --gl takes the GL backend, the one WebGL2 browsers get, to check a frame draws without WebGPU-only features.
    let backends = if args.gl { wgpu::Backends::GL } else { wgpu::Backends::PRIMARY };
    let instance =
        wgpu::Instance::new(wgpu::InstanceDescriptor { backends, ..wgpu::InstanceDescriptor::new_without_display_handle() });
    let adapter = pollster::block_on(instance.request_adapter(&Default::default()))?;
    let limits = if args.gl { wgpu::Limits::downlevel_webgl2_defaults() } else { wgpu::Limits::default() };
    // Timestamp queries where the GPU has them, to print the time each pass takes.
    let timing = adapter.features() & wgpu::Features::TIMESTAMP_QUERY;
    let (device, queue) = pollster::block_on(adapter.request_device(&wgpu::DeviceDescriptor {
        required_features: timing,
        required_limits: limits.using_resolution(adapter.limits()),
        ..Default::default()
    }))?;
    eprintln!("{:?}", adapter.get_info().backend);

    let started = Instant::now();
    let recorded = args.recording.as_ref().map(|p| zwl::read_recording(p)).transpose()?;
    let bytes = match &args.design {
        None => recorded.clone().ok_or("no recording")?,
        Some(design) => {
            let w = built::world(design)?;
            match (&args.route, &recorded) {
                (Some((id, km)), None) => {
                    let at = built::position(&w, id, *km)?;
                    let mut bytes = built::stream(&w, &built::wanted(&w, at.0, at.1));
                    bytes.extend(built::chase_frame(&w, at));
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
    if let Some(dir) = &args.assets {
        scene.set_assets(&device, &queue, assets::Library::from_dir(dir));
    }
    let mut count = 0;
    let mut placed = Vec::new();
    while let Some(message) = reader.next() {
        let message = message?;
        if let (Some(_), zwl::Message::Tile(t)) = (args.near_kind, &message) {
            placed.extend(t.instances.iter().cloned());
        }
        scene.apply(&device, &queue, message);
        count += 1;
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
    let mut renderer = render::Renderer::new(&device, &queue, FORMAT);
    renderer.enable_gpu_timer(&device, &queue);
    renderer.ground_cover = args.ground;
    let (width, height) = args.size;
    let target = device.create_texture(&wgpu::TextureDescriptor {
        label: Some("shot"),
        size: wgpu::Extent3d { width, height, depth_or_array_layers: 1 },
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format: FORMAT,
        usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::COPY_SRC,
        view_formats: &[],
        texture_binding_view_dimension: None,
    });
    let view = target.create_view(&Default::default());
    // The first frame compiles pipelines; time the second. The temporal resolve settles over the jitter's cycle.
    renderer.render(&device, &queue, &scene, &view, args.size);
    device.poll(wgpu::PollType::wait_indefinitely())?;
    let frame = Instant::now();
    renderer.render(&device, &queue, &scene, &view, args.size);
    device.poll(wgpu::PollType::wait_indefinitely())?;
    eprintln!("frame {:.2?} (cpu + gpu, unpipelined)", frame.elapsed());
    // Back to back, as a frame loop runs them, so the CPU and GPU overlap.
    let run = Instant::now();
    let frames: u32 = std::env::var("RIDE_FRAMES").ok().and_then(|f| f.parse().ok()).unwrap_or(60);
    let mut cpu = std::time::Duration::ZERO;
    for _ in 0..frames {
        let t = Instant::now();
        renderer.render(&device, &queue, &scene, &view, args.size);
        cpu += t.elapsed();
    }
    device.poll(wgpu::PollType::wait_indefinitely())?;
    eprintln!("frame {:.2?} pipelined, {:.2?} of it on the cpu (mean of {frames})", run.elapsed() / frames, cpu / frames);
    if renderer.timer.is_some() {
        // A few frames' passes, timed alone, so the numbers are the GPU's own.
        let mut sums: Vec<(&str, f32)> = Vec::new();
        for _ in 0..20 {
            renderer.render(&device, &queue, &scene, &view, args.size);
            for (label, ms) in renderer.timer.as_ref().unwrap().read(&device) {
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
    }

    let image = read_back(&device, &queue, &target, args.size)?;
    image.save(&args.out)?;
    eprintln!("wrote {}", args.out.display());
    Ok(())
}

fn read_back(
    device: &wgpu::Device,
    queue: &wgpu::Queue,
    texture: &wgpu::Texture,
    (width, height): (u32, u32),
) -> Result<image::RgbaImage, Box<dyn std::error::Error>> {
    let row = (width * 4).next_multiple_of(wgpu::COPY_BYTES_PER_ROW_ALIGNMENT);
    let buffer = device.create_buffer(&wgpu::BufferDescriptor {
        label: Some("read back"),
        size: (row * height) as u64,
        usage: wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::MAP_READ,
        mapped_at_creation: false,
    });
    let mut encoder = device.create_command_encoder(&Default::default());
    encoder.copy_texture_to_buffer(
        texture.as_image_copy(),
        wgpu::TexelCopyBufferInfo {
            buffer: &buffer,
            layout: wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(row), rows_per_image: Some(height) },
        },
        wgpu::Extent3d { width, height, depth_or_array_layers: 1 },
    );
    queue.submit([encoder.finish()]);
    buffer.slice(..).map_async(wgpu::MapMode::Read, |_| {});
    device.poll(wgpu::PollType::wait_indefinitely())?;
    let mapped = buffer.slice(..).get_mapped_range()?;
    let mut pixels = Vec::with_capacity((width * height * 4) as usize);
    for y in 0..height as usize {
        pixels.extend_from_slice(&mapped[y * row as usize..y * row as usize + width as usize * 4]);
    }
    Ok(image::RgbaImage::from_raw(width, height, pixels).ok_or("bad image size")?)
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
