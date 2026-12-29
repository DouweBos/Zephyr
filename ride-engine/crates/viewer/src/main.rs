//! Renders a WorldLink recording offscreen to a PNG, as Zephyr World's `--replay --shot` does in Godot.
//!
//!     ride-viewer <recording.zwl[.gz]> <out.png> [--size 1920x1080] [--gl] [--assets <world/assets>] [--standing s] [--sprint s]
//!                 [--atmosphere <file.zwl[.gz]>]

use std::path::PathBuf;
use std::time::Instant;

const FORMAT: wgpu::TextureFormat = wgpu::TextureFormat::Rgba8UnormSrgb;

struct Args {
    recording: PathBuf,
    out: PathBuf,
    size: (u32, u32),
    gl: bool,
    /// Zephyr World's assets, to dress the scene with its trees and riders.
    assets: Option<PathBuf>,
    /// Every dressed rider held out of the saddle and sprinting by these, 0 to 1.
    pose: Option<(f32, f32)>,
    /// Fed after the recording, as Godot's --atmosphere= lays an hour and weather over a replay.
    atmosphere: Option<PathBuf>,
}

fn args() -> Result<Args, String> {
    let mut rest = std::env::args().skip(1);
    let (mut positional, mut size, mut gl, mut assets, mut pose) = (Vec::new(), (1920, 1080), false, None, None::<(f32, f32)>);
    let mut atmosphere = None;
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
            _ => positional.push(PathBuf::from(arg)),
        }
    }
    let [recording, out] = <[PathBuf; 2]>::try_from(positional)
        .map_err(|_| "usage: ride-viewer <recording.zwl[.gz]> <out.png> [--size WxH] [--gl] [--atmosphere <file>]")?;
    Ok(Args { recording, out, size, gl, assets, pose, atmosphere })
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
    let bytes = zwl::read_recording(&args.recording)?;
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
    while let Some(message) = reader.next() {
        scene.apply(&device, &queue, message?);
        count += 1;
    }
    eprintln!(
        "{count} messages, {} tiles, {} models in {:.2?}",
        scene.tiles.len(),
        scene.models.len(),
        started.elapsed()
    );

    let mut renderer = render::Renderer::new(&device, &queue, FORMAT);
    renderer.enable_gpu_timer(&device, &queue);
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
        let total: f32 = sums.iter().map(|s| s.1).sum::<f32>() / 20.0;
        let passes: Vec<String> = sums.iter().map(|(l, ms)| format!("{l} {:.2}", ms / 20.0)).collect();
        eprintln!("gpu {total:.2} ms: {}", passes.join(", "));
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
