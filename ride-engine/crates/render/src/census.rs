//! What the frame would draw of the scenery at all, wherever the camera looks: each placement's place, size and where
//! it comes from, for tools that check large scenery is in long before the rider reaches it (the viewer's `--popin`).

use glam::{Vec2, Vec3};

use crate::mesh::{GpuMesh, Instance};

/// Where a placement comes from: the tiles' scenery, their trees, or the ground cover's layers and woods.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub enum Source {
    Tile,
    TileTree,
    CoverBig,
    CoverFar,
    CoverTree,
}

#[derive(Clone, Copy, Debug)]
pub struct Seen {
    pub source: Source,
    /// The scenery kind and variant (a tree's kind and model; the cover's own models kind 255).
    pub model: (u8, u8),
    pub at: Vec3,
    /// Its largest side, metres.
    pub size: f32,
}

/// Placements' origins and scales (their largest axis), as the census reads them.
pub(crate) fn spots(list: &[Instance]) -> Vec<[f32; 4]> {
    list.iter()
        .map(|i| {
            let m = glam::Mat4::from_cols_array_2d(&i.model);
            let scale = m.x_axis.truncate().length().max(m.y_axis.truncate().length()).max(m.z_axis.truncate().length());
            m.w_axis.truncate().extend(scale).to_array()
        })
        .collect()
}

/// The box round placements' spheres of `radius` (at scale 1).
pub(crate) fn reach(spots: &[[f32; 4]], radius: f32) -> (Vec3, Vec3) {
    spots.iter().fold((Vec3::MAX, Vec3::MIN), |(lo, hi), s| {
        let (p, r) = (Vec3::new(s[0], s[1], s[2]), radius * s[3]);
        (lo.min(p - r), hi.max(p + r))
    })
}

/// A model's largest side in its own space.
pub(crate) fn extent(parts: &[GpuMesh]) -> f32 {
    let (lo, hi) = parts.iter().fold((Vec3::MAX, Vec3::MIN), |(lo, hi), p| (lo.min(p.min.into()), hi.max(p.max.into())));
    if parts.is_empty() { 0.0 } else { (hi - lo).max_element() }
}

impl crate::Renderer {
    /// Placements reaching past the box their tile's run is culled by (`batch`): kind, variant and how far past,
    /// metres. None should.
    pub fn overhangs(&self, scene: &crate::Scene) -> Vec<((u8, u8), f32)> {
        let mut out = Vec::new();
        for tile in scene.tiles.values() {
            let (mut lo, mut hi) = (Vec3::MAX, Vec3::MIN);
            for s in &tile.surfaces {
                lo = lo.min(s.min.into());
                hi = hi.max(s.max.into());
            }
            hi.y += 60.0;
            for g in &tile.groups {
                let Some(model) = scene.models.get(&g.model) else { continue };
                let r = extent(&model.parts) * 0.5;
                let (lo, hi) = { let (a, b) = reach(&g.spots, r); (a.min(lo), b.max(hi)) };
                for s in &g.spots {
                    let p = Vec3::new(s[0], s[1], s[2]);
                    let reach = r * s[3];
                    let past = ((lo - (p - reach)).max(Vec3::ZERO).max((p + reach) - hi)).max_element();
                    if past > 1.0 {
                        out.push((g.model, past));
                    }
                }
            }
        }
        out
    }

    /// Every placement of scenery the frame from `eye` would draw, were it in view: the tiles' (drawn wherever their
    /// tile is in) and the ground cover's, within each layer's reach.
    pub fn census(&self, scene: &crate::Scene, eye: Vec3, out: &mut dyn FnMut(Seen)) {
        for tile in scene.tiles.values() {
            for g in &tile.groups {
                let Some(model) = scene.models.get(&g.model) else { continue };
                let size = extent(&model.parts);
                for s in &g.spots {
                    out(Seen { source: Source::Tile, model: g.model, at: Vec3::new(s[0], s[1], s[2]), size: size * s[3] });
                }
            }
            for t in &tile.trees {
                trees(Source::TileTree, t, out);
            }
        }
        if self.ground_cover {
            self.ground.census(scene, Vec2::new(eye.x, eye.z), out);
        }
    }
}

pub(crate) fn trees(source: Source, t: &crate::dressing::TreeGroup, out: &mut dyn FnMut(Seen)) {
    for s in &t.spots {
        out(Seen { source, model: (t.kind, t.variant as u8), at: Vec3::new(s[0], s[1], s[2]), size: s[3] });
    }
}
