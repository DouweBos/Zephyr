//! Summit Isle's gates as windows (spec/composites/climb-islands.md): where a gate leads, drawn from the camera carried
//! through it to the far side, cut where the near veil lands there and scissored to the opening, for the veil to show. The
//! far island shares the world's space, so this is the scene again from another eye, lighter: no shadows, grass or life.

use glam::{Mat4, Vec3, Vec4, Vec4Swizzles};

/// How near a gate its window starts to open, and where it's wholly open, metres from the camera.
pub const WINDOW_FAR: f32 = 130.0;
pub const WINDOW_FULL: f32 = 90.0;
/// How much of the way to open or close a frame when the far side comes in or goes.
const FADE_STEP: f32 = 1.0 / 30.0;

/// A gate the camera looks into and the gate it comes out of, in the renderer's world (x east, y up, z south).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Portal {
    /// The gate's middle on the road, and the way riders ride into it.
    pub into: (Vec3, Vec3),
    /// Where the near gate's middle lands on the far road, and the way riders ride on there: behind the far gate by the
    /// gate's ridden metres, as the route puts them (past the near veil, then behind the far one).
    pub out: (Vec3, Vec3),
    /// The far gate's middle, its model left out of the window for the near gate's frame to stand in for.
    pub far_gate: Vec3,
    /// The opening at the gate's scale: half its width, and its height over the road, metres.
    pub half_width: f32,
    pub height: f32,
    /// Whether the far side's tiles are in, so the window has something to show.
    pub ready: bool,
}

impl Portal {
    /// A gate's frame: its middle, -Z the way riders ride through, +Y up.
    fn frame((at, forward): (Vec3, Vec3)) -> Mat4 {
        let z = -Vec3::new(forward.x, 0.0, forward.z).normalize();
        let x = Vec3::Y.cross(z).normalize();
        Mat4::from_cols(x.extend(0.0), Vec3::Y.extend(0.0), z.extend(0.0), at.extend(1.0))
    }

    /// The near side carried through to the far: the gate's frame onto where it lands.
    pub fn through(&self) -> Mat4 {
        Self::frame(self.out) * Self::frame(self.into).inverse()
    }

    /// The opening's corners on the near side, a little past the veil's edges so the scissor never clips it.
    pub fn corners(&self) -> [Vec3; 4] {
        let f = Self::frame(self.into);
        let (w, h) = (self.half_width + 0.3, self.height + 0.3);
        [(-w, -0.5), (w, -0.5), (w, h), (-w, h)].map(|(x, y)| f.transform_point3(Vec3::new(x, y, 0.0)))
    }

    /// The near gate's plane, positive on past it: what the window shows lies there.
    pub fn near_plane(&self) -> Vec4 {
        plane(self.into)
    }

    /// The near veil's plane carried through, positive on along the road out: what's behind it is cut away.
    pub fn far_plane(&self) -> Vec4 {
        plane(self.out)
    }

    /// How far the way through turns riders about the vertical, radians (`Mat3::from_rotation_y`'s sense).
    pub fn yaw(&self) -> f32 {
        let r = self.through().transform_vector3(Vec3::X);
        (-r.z).atan2(r.x)
    }

    /// Whether `eye` is on the side riders come from, facing the veil's front.
    pub fn faces(&self, eye: Vec3) -> bool {
        self.near_plane().dot(eye.extend(1.0)) < -0.05
    }
}

fn plane((at, forward): (Vec3, Vec3)) -> Vec4 {
    let n = Vec3::new(forward.x, 0.0, forward.z).normalize();
    n.extend(-n.dot(at))
}

/// `projection` (reversed depth, infinite far plane) with its near plane swapped for `plane`, a plane in view space
/// with what's kept on its positive side: Lengyel's oblique near plane, scaled so no far point falls behind depth 0.
pub fn oblique(projection: Mat4, plane: Vec4) -> Mat4 {
    // The furthest the plane's value grows along a unit of depth, over the frustum's corner rays (z = -1).
    let reach = plane.x.abs() / projection.x_axis.x + plane.y.abs() / projection.y_axis.y - plane.z;
    let k = if reach > 1e-6 { 1.0 / reach } else { 1.0 };
    let mut rows = projection.transpose();
    rows.z_axis = rows.w_axis - plane * k;
    rows.transpose()
}

/// A plane in the world as seen from a camera whose camera-to-world is `camera`.
pub fn in_view(camera: Mat4, plane: Vec4) -> Vec4 {
    camera.transpose() * plane
}

/// The pixels of a `size` frame that `corners` cover through `clip_from_world` (x, y, width, height), all of it when
/// one lies behind the eye, or none when they're wholly off it.
pub fn scissor(clip_from_world: Mat4, corners: &[Vec3], size: (u32, u32)) -> Option<[u32; 4]> {
    let (mut lo, mut hi) = (glam::Vec2::splat(f32::MAX), glam::Vec2::splat(f32::MIN));
    let clip: Vec<Vec4> = corners.iter().map(|c| clip_from_world * c.extend(1.0)).collect();
    // Wholly behind the eye, nothing; straddling it, the opening may reach any edge.
    if clip.iter().all(|p| p.w < -0.05) {
        return None;
    }
    for p in clip {
        if p.w < 0.05 {
            return Some([0, 0, size.0, size.1]);
        }
        let ndc = p.xy() / p.w;
        let px = glam::Vec2::new((ndc.x * 0.5 + 0.5) * size.0 as f32, (0.5 - ndc.y * 0.5) * size.1 as f32);
        (lo, hi) = (lo.min(px), hi.max(px));
    }
    // A couple of pixels over for the jitter and the resolve's neighbourhood.
    let (x0, y0) = ((lo.x - 2.0).floor().max(0.0) as u32, (lo.y - 2.0).floor().max(0.0) as u32);
    let (x1, y1) = ((hi.x + 2.0).ceil().min(size.0 as f32) as u32, (hi.y + 2.0).ceil().min(size.1 as f32) as u32);
    (x1 > x0 && y1 > y0).then_some([x0, y0, x1 - x0, y1 - y0])
}

/// `clip` narrowed to a pixel rect of a `size` frame: its side planes then bound only the rect, to cull to it.
pub fn narrowed(clip: Mat4, [x, y, w, h]: [u32; 4], size: (u32, u32)) -> Mat4 {
    let to_ndc = |p: f32, n: u32| p / n as f32 * 2.0 - 1.0;
    let (x0, x1) = (to_ndc(x as f32, size.0), to_ndc((x + w) as f32, size.0));
    // Pixel rows run down, NDC's y up.
    let (y1, y0) = (-to_ndc(y as f32, size.1), -to_ndc((y + h) as f32, size.1));
    let s = Mat4::from_cols(
        Vec4::new(2.0 / (x1 - x0), 0.0, 0.0, 0.0),
        Vec4::new(0.0, 2.0 / (y1 - y0), 0.0, 0.0),
        Vec4::Z,
        Vec4::new(-(x0 + x1) / (x1 - x0), -(y0 + y1) / (y1 - y0), 0.0, 1.0),
    );
    s * clip
}

/// How much of the way through the gate's turn the window's sun takes at `distance` metres from the gate: all of it
/// while the near road shows beside the seam, so the far road takes the light as the near one does and the paving reads
/// one colour through it; none in the last few metres, where the window fills the frame, so the cut lands on the far
/// side's own light.
pub fn lit_as_near(distance: f32) -> f32 {
    let t = ((distance - 2.5) / (10.0 - 2.5)).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

/// How open the window is at `distance` metres: shut past `WINDOW_FAR`, wholly open inside `WINDOW_FULL`.
pub fn reach(distance: f32) -> f32 {
    let t = ((WINDOW_FAR - distance) / (WINDOW_FAR - WINDOW_FULL)).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

/// How far the window has opened onto the far side as it comes in: snapped on a cut or a fresh view, else eased.
pub fn ease(fade: f32, ready: bool, fresh: bool) -> f32 {
    let target = if ready { 1.0 } else { 0.0 };
    if fresh {
        return target;
    }
    fade + (target - fade).clamp(-FADE_STEP, FADE_STEP)
}

#[cfg(test)]
#[path = "portal_tests.rs"]
mod tests;
