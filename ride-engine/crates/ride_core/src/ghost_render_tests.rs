//! The ghost drawn: its pipelines build, it shows see-through where it stands, and nothing of it is left once it's gone.

use glam::{Mat4, Vec3};

use crate::live::avatar::{self, PIECES};
use crate::Engine;

const SIZE: (u32, u32) = (320, 180);
const KIT: &str = r#"[{"index":0,"build":0,"frameScale":1.0,"jersey":[0.8,0.1,0.1],"accent":[1,1,1],"skin":[0.8,0.6,0.5],
  "hair":[0.2,0.1,0.05],"frame":[0.1,0.1,0.1],"helmet":[1,1,1],"lens":[0,0,0],"socks":[1,1,1],"shoes":[0,0,0],
  "bibs":[0,0,0],"rubber":[0.05,0.05,0.05]}]"#;

fn frame(engine: &mut Engine) -> Vec<u8> {
    let texture = engine.device.create_texture(&wgpu::TextureDescriptor {
        label: None,
        size: wgpu::Extent3d { width: SIZE.0, height: SIZE.1, depth_or_array_layers: 1 },
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format: engine.renderer.format,
        usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::COPY_SRC,
        view_formats: &[],
        texture_binding_view_dimension: None,
    });
    let view = texture.create_view(&Default::default());
    for _ in 0..3 {
        engine.renderer.render(&engine.device, &engine.queue, &engine.scene, &view, SIZE);
    }
    crate::still::read_back(&engine.device, &engine.queue, &texture, SIZE).unwrap()
}

#[test]
fn the_ghost_draws_see_through_and_goes() {
    let assets = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../world/assets");
    if !assets.join("generated/rider/rider_0.glb").is_file() {
        return;
    }
    let instance = wgpu::Instance::default();
    let Ok(mut engine) = pollster::block_on(Engine::new(&instance, None, SIZE)) else { return };
    engine.scene.set_assets(&engine.device, &engine.queue, assets::Library::from_dir(assets));
    engine.dress_riders(KIT).unwrap();
    engine.scene.camera.transform = avatar::looking(Vec3::new(0.0, 1.0, 4.0), Vec3::new(0.0, 0.8, 0.0), Vec3::Y);
    // You far off screen, so only the ghost is in the picture.
    let away = vec![avatar::transform(Mat4::from_translation(Vec3::new(0.0, -2000.0, 0.0))); PIECES];
    engine.scene.apply(&engine.device, &engine.queue, zwl::Message::Frame(zwl::Frame {
        camera: avatar::transform(engine.scene.camera.transform),
        field_of_view: 50.0,
        riders: vec![zwl::FrameRider { pieces: away, standing: 0.0, sprint: 0.0 }],
        view: 0,
    }));
    let empty = frame(&mut engine);
    let placed = zwl::FrameRider { pieces: vec![avatar::transform(Mat4::IDENTITY); PIECES], standing: 0.0, sprint: 0.0 };
    engine.scene.pose_ghost(&engine.queue, Some(&placed));
    let ghosted = frame(&mut engine);
    // The sky drifts from frame to frame; the ghost changes pixels by far more.
    let differ = |a: &[u8], b: &[u8]| a.chunks_exact(4).zip(b.chunks_exact(4)).filter(|(p, q)| p.iter().zip(q.iter()).any(|(x, y)| x.abs_diff(*y) > 12)).count();
    let changed = differ(&empty, &ghosted);
    assert!(changed > 200, "the ghost covers part of the frame: {changed} pixels");
    // See-through: nowhere does it paint over the frame outright.
    let largest = empty.iter().zip(&ghosted).map(|(a, b)| (*a as i32 - *b as i32).abs()).max().unwrap_or(0);
    assert!(largest < 200, "{largest}");
    engine.scene.pose_ghost(&engine.queue, None);
    let after = frame(&mut engine);
    assert!(differ(&empty, &after) < 20, "nothing of it is left once it's gone");
}
