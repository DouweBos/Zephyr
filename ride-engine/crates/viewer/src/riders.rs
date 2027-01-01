//! `--riders n`: you and n others dressed and posed on the road round you, to time a busy Aeolia (the app draws 45:
//! a pacer's group of 15 close by, the rest spread along the road ahead and behind).

use glam::{Mat4, Vec3};
use meshes::World;
use ride_core::dress::Kit;
use ride_core::live::avatar::Avatar;

/// Metres from you along the road and metres right of the middle, for rider `k` (you are 0).
fn spot(k: usize, bunch: bool) -> (f64, f64) {
    if bunch && k > 0 {
        // A race bunch: rows of four, staggered, from 8 m behind you forward, you in a gap between two rows.
        let (row, file) = ((k - 1) / 4, (k - 1) % 4);
        let stagger = if row % 2 == 0 { 0.0 } else { 0.3 };
        return (-6.65 + row as f64 * 1.9, -1.8 + file as f64 * 1.2 + stagger);
    }
    match k {
        0 => (0.0, 0.0),
        // The group: pairs from 2 m to 30 m ahead.
        1..=15 => (2.0 + ((k - 1) / 2) as f64 * 3.8, if k % 2 == 0 { -0.7 } else { 0.7 }),
        // The rest, every 22 m from 150 m behind, alternating sides.
        _ => (-150.0 + (k - 16) as f64 * 22.0, if k % 2 == 0 { -1.2 } else { 1.2 }),
    }
}

fn kit(k: usize) -> Kit {
    let hue = |s: f32| {
        let t = (k as f32 * 0.137 + s).fract() * std::f32::consts::TAU;
        [0.5 + 0.45 * t.cos(), 0.5 + 0.45 * (t + 2.1).cos(), 0.5 + 0.45 * (t + 4.2).cos()]
    };
    let mut kit = Kit {
        index: k as u8,
        build: (k % 8) as u8,
        frame_scale: 0.94 + (k % 5) as f32 * 0.03,
        jersey: hue(0.0),
        accent: hue(0.4),
        skin: [0.8, 0.6, 0.48],
        hair: [0.2, 0.14, 0.1],
        frame: hue(0.7),
        helmet: [0.95; 3],
        lens: [0.1; 3],
        socks: [0.95; 3],
        shoes: [0.1; 3],
        bibs: [0.05; 3],
        rubber: [0.08; 3],
        gloves: None,
        look: None,
    };
    // VIEWER_GARAGE_LOOKS=1 dresses everyone in a Garage look cycling the frames, the last three designs and gloves.
    if std::env::var_os("VIEWER_GARAGE_LOOKS").is_some() {
        kit.gloves = Some(hue(0.4));
        kit.look = Some(ride_core::dress::LookJson {
            design: 5 + (k % 3) as u8,
            sponsor: 0,
            helmet: [0.95; 3],
            lens: [0.1; 3],
            hair: [0.2, 0.14, 0.1],
            fade: hue(0.2),
            rims: [30, 50, 80][k % 3],
            tan_walls: false,
            hair_style: 0,
            frame_model: (k % 3) as u8,
        });
    }
    kit
}

fn transform(m: Mat4) -> zwl::Transform {
    let c = m.to_cols_array_2d();
    zwl::Transform { basis: [[c[0][0], c[0][1], c[0][2]], [c[1][0], c[1][1], c[1][2]], [c[2][0], c[2][1], c[2][2]]], origin: [c[3][0], c[3][1], c[3][2]] }
}

/// Dresses `n` others and you into `scene` and poses everyone `km` along route `id` (`bunch`: all in one race bunch
/// round you), keeping the scene's camera.
pub fn add(scene: &mut render::Scene, device: &wgpu::Device, queue: &wgpu::Queue, w: &World, id: &str, km: f64, n: usize, bunch: bool) -> Result<(), String> {
    let route = w.route(id).ok_or_else(|| format!("no route {id}"))?;
    let mut riders = Vec::new();
    for k in 0..=n {
        let kit = kit(k);
        if let Some(look) = kit.look_payload() {
            scene.apply(device, queue, zwl::Message::Other(8, look));
        }
        scene.apply(device, queue, zwl::Message::Rider(kit.rider()));
        let (along, right) = spot(k, bunch);
        let p = route.position((km * 1000.0 + along).max(0.0));
        let (x, y) = (p.x + right * p.heading.sin(), p.y - right * p.heading.cos());
        let at = Vec3::new(x as f32, p.elevation_m as f32 + 0.08, -y as f32);
        let ahead = Vec3::new(p.heading.cos() as f32, 0.0, -(p.heading.sin() as f32));
        let root = glam::camera::rh::view::look_at_mat4(at, at + ahead, Vec3::Y).inverse();
        // VIEWER_SIDE=<k>: the camera 3 m off rider k's right, looking at their bike.
        if std::env::var("VIEWER_SIDE").ok().and_then(|v| v.parse::<usize>().ok()) == Some(k) {
            let side = Vec3::new(ahead.z, 0.0, -ahead.x) * -4.0;
            let target = at + Vec3::Y * 0.7;
            scene.camera.transform = glam::camera::rh::view::look_at_mat4(target + side + Vec3::Y * 0.3, target, Vec3::Y).inverse();
        }
        let avatar = Avatar::new(kit.frame_scale, k as f32 * 0.9);
        let pieces = avatar.pieces(root).into_iter().map(transform).collect();
        riders.push(zwl::FrameRider { pieces, standing: 0.0, sprint: 0.0 });
    }
    let camera = transform(scene.camera.transform);
    let field_of_view = scene.camera.field_of_view;
    scene.apply(device, queue, zwl::Message::Frame(zwl::Frame { camera, field_of_view, riders, view: 0 }));
    Ok(())
}

/// `--crowd` on a route: fans two deep along both verges from 20 m behind you to 80 m ahead, as on a summit finish.
pub fn fans(scene: &mut render::Scene, w: &World, id: &str, km: f64) -> Result<usize, String> {
    let route = w.route(id).ok_or_else(|| format!("no route {id}"))?;
    // Life draws by its instances' own cells, so any near tile can carry them.
    let Some(&key) = scene.tiles.keys().find(|k| k.level == 0) else { return Ok(0) };
    let mut placed = Vec::new();
    for (i, along) in (-20..80).step_by(2).enumerate() {
        for (j, side) in [-1.0f64, 1.0].into_iter().enumerate() {
            for deep in 0..2 {
                let h = (i * 7 + j * 3 + deep * 5) as u8;
                let p = route.position(km * 1000.0 + along as f64 + deep as f64 * 0.9);
                let right = side * (4.6 + deep as f64 * 1.0 + (h % 3) as f64 * 0.15);
                let (x, y) = (p.x + right * p.heading.sin(), p.y - right * p.heading.cos());
                let at = Vec3::new(x as f32, p.elevation_m as f32, -y as f32);
                // Facing the road, a quarter turn from the heading.
                let facing = glam::Mat3::from_rotation_y(p.heading as f32 + if side > 0.0 { 0.0 } else { std::f32::consts::PI });
                let basis = [facing.x_axis.to_array(), facing.y_axis.to_array(), facing.z_axis.to_array()];
                // Every pose but the runner's (8), every build.
                let variant = (h % 8) * 8 + (h / 3) % 8;
                placed.push(zwl::Instance { kind: 37, variant, transform: zwl::Transform { basis, origin: at.to_array() } });
            }
        }
    }
    let n = placed.len();
    let tile = scene.tiles.get_mut(&key).ok_or("no tile")?;
    std::sync::Arc::make_mut(&mut tile.life).extend(placed);
    Ok(n)
}
