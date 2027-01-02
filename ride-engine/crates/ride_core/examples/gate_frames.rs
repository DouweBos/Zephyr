//! Rides a route through a portal gate offscreen, as the app's window would, and prints each frame's time round the
//! cut (the stream's pump, the renderer's CPU, the GPU), so a hitch at the cut shows as a number.
//!
//!     cargo run --release -p ride_core --example gate_frames -- [route] [start m] [seconds] [WxH]

use std::path::PathBuf;
use std::sync::Arc;
use std::time::Instant;
use world::climb_data::ClimbData;
use world::{AeoliaDesign, AeoliaLand, WorldMap};

fn main() {
    let mut args = std::env::args().skip(1);
    let id = args.next().unwrap_or_else(|| "market-to-the-alpe".into());
    let start_m: f64 = args.next().and_then(|v| v.parse().ok()).unwrap_or(9400.0);
    let seconds: f64 = args.next().and_then(|v| v.parse().ok()).unwrap_or(40.0);
    let size = args.next().and_then(|s| s.split_once('x').and_then(|(w, h)| Some((w.parse().ok()?, h.parse().ok()?)))).unwrap_or((1920u32, 1080u32));
    let repo = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../..");
    let resources = repo.join("Packages/ZephyrKit/Sources/ZephyrKit/Resources");
    let design = AeoliaDesign::parse(&std::fs::read_to_string(resources.join("Aeolia/aeolia.json")).unwrap()).unwrap();
    let mut files: Vec<_> = std::fs::read_dir(resources.join("Climbs")).unwrap().map(|e| e.unwrap().path()).collect();
    files.sort();
    let climbs = files.iter().map(|p| ClimbData::read(&std::fs::read(p).unwrap()).expect("climb")).collect();
    let map = WorldMap::new(Arc::new(AeoliaLand::new(design)), climbs, vec![]);
    let route = world::route_library::by_id(&map, &id).expect("no such route");
    let gates: Vec<f64> = route.portals_m.clone();
    let route = ride_core::route_json::route_from_json(&ride_core::route_json::route_to_json(&route)).unwrap();

    let instance = wgpu::Instance::new(wgpu::InstanceDescriptor::new_without_display_handle());
    let mut engine = pollster::block_on(ride_core::Engine::new(&instance, None, size)).unwrap();
    let assets_dir = repo.join("world/assets");
    for name in assets::FILES {
        if let Ok(bytes) = std::fs::read(assets_dir.join(name)) {
            engine.load_asset(name, bytes);
        }
    }
    engine.dress();
    engine.build_world(ride_core::world_source::WorldSource {
        design: resources.join("Aeolia/aeolia.json"),
        climbs: resources.join("Climbs"),
        islands: vec![],
        level: Some(repo.join("world/level/aeolia")),
        streamed: None,
    });
    let options = ride_core::RideOptions { start_m, ftp: 250.0, kg: 72.0, threshold_hr: 170.0, day: 9130, unix: 1.8e9 };
    engine.start_ride(route, options);
    engine.ride.as_mut().unwrap().manual = Some((std::env::var("WATTS").ok().and_then(|w| w.parse().ok()).unwrap_or(260.0), 90.0));

    let texture = engine.device.create_texture(&wgpu::TextureDescriptor {
        label: Some("window"),
        size: wgpu::Extent3d { width: size.0, height: size.1, depth_or_array_layers: 1 },
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format: engine.renderer.format,
        usage: wgpu::TextureUsages::RENDER_ATTACHMENT,
        view_formats: &[],
        texture_binding_view_dimension: None,
    });
    let view = texture.create_view(&Default::default());
    let wait = |e: &ride_core::Engine| {
        let _ = e.device.poll(wgpu::PollType::wait_indefinitely());
    };
    // The loading card: build round the start before riding.
    engine.advance(0.0);
    let t0 = Instant::now();
    while engine.world_progress() < 1.0 && t0.elapsed().as_secs() < 300 {
        engine.pump_world();
        engine.renderer.render(&engine.device, &engine.queue, &engine.scene, &view, size);
        wait(&engine);
    }
    eprintln!("world in {:.1?}; gates at {gates:?}", t0.elapsed());
    let dt = 1.0 / 60.0;
    let frames = (seconds * 60.0) as usize;
    let mut last = (0.0f32, 0.0f32);
    let mut worst = (0.0f64, 0usize);
    // Each frame's line, the last second's kept, so a cut prints the second either side of it.
    let mut recent: std::collections::VecDeque<String> = Default::default();
    let (mut after, mut cuts) = (0usize, vec![]);
    for n in 0..frames {
        let a = Instant::now();
        engine.advance(dt as f32);
        let b = Instant::now();
        engine.pump_world();
        let c = Instant::now();
        engine.renderer.render(&engine.device, &engine.queue, &engine.scene, &view, size);
        let d = Instant::now();
        wait(&engine);
        let e = Instant::now();
        let ms = |x: Instant, y: Instant| (y - x).as_secs_f64() * 1000.0;
        let total = ms(a, e);
        let t = engine.scene.camera.transform.w_axis;
        let step = ((t.x - last.0).powi(2) + (t.z - last.1).powi(2)).sqrt();
        last = (t.x, t.z);
        if total > worst.0 && n > 5 {
            worst = (total, n);
        }
        let line = format!(
            "{n:5} step {step:8.2} m | advance {:5.2} pump {:5.2} render {:5.2} gpu {:5.2} = {total:6.2} ms  tiles {}",
            ms(a, b),
            ms(b, c),
            ms(c, d),
            ms(d, e),
            engine.scene.tiles.len()
        );
        if step > 500.0 && n > 0 {
            recent.drain(..).for_each(|l| println!("{l}"));
            println!("{line}  <- cut");
            cuts.push(total);
            after = 60;
        } else if after > 0 || std::env::var("ALL").is_ok() {
            println!("{line}");
            after = after.saturating_sub(1);
        } else {
            recent.push_back(line);
            if recent.len() > 60 {
                recent.pop_front();
            }
        }
    }
    println!("cuts {cuts:.2?} ms; worst frame {:.2} ms at {}", worst.0, worst.1);
}
