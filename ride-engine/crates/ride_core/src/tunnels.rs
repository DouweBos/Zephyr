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

/// The tunnels a route rides through, from its own points: for the web, whose world lives in its workers. The
/// shoulder isn't on the route, so the bore is as wide as the widest (a main road's) would be.
pub fn bores_on_route(route: &world::route::Route) -> Vec<render::TunnelBore> {
    route
        .tunnels
        .iter()
        .filter_map(|t| {
            let line: Vec<(Vec3, f32)> = route
                .points
                .iter()
                .filter(|p| p.distance_m >= t.start_m - 2.0 && p.distance_m <= t.end_m + 2.0)
                .map(|p| (Vec3::new(p.x as f32, p.elevation_m as f32, -p.y as f32), (p.distance_m - t.start_m) as f32))
                .collect();
            let half = route.surfaces.iter().find(|s| s.start_m <= t.start_m && t.start_m < s.end_m).map_or(world::road::ROAD_HALF_WIDTH, |s| s.half_width);
            (line.len() >= 2).then(|| render::TunnelBore {
                line,
                length_m: t.length_m() as f32,
                clear_half_m: world::tunnel::clear_half_width(half, 1.1) as f32,
                style: t.style.index() as u8,
            })
        })
        .collect()
}
