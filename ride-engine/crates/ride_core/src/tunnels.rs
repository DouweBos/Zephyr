//! The world's tunnels as the renderer lights and culls them (render's `tunnel_light`).

use glam::Vec3;

/// Each tunnel's centre line on its road, portal to portal, in world space.
pub fn bores(w: &meshes::World) -> Vec<render::TunnelBore> {
    meshes::tunnels::bores(w)
        .iter()
        .map(|b| {
            let t = &b.tunnel;
            let line = b
                .line
                .iter()
                .filter(|p| p.3 >= t.start_m - 2.0 && p.3 <= t.end_m + 2.0)
                .map(|p| (Vec3::new(p.0 as f32, p.2 as f32, -p.1 as f32), (p.3 - t.start_m) as f32))
                .collect();
            render::TunnelBore { line, length_m: t.length_m() as f32, clear_half_m: b.clear_half_m as f32, style: t.style.index() as u8 }
        })
        .collect()
}
