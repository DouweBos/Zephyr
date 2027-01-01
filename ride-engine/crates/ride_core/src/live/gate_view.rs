//! A camera that reaches a gate's veil before its rider reaches the gate's middle is carried through it
//! (spec/composites/climb-islands.md): the window showed the far side from just that spot, so the view carries on.

use glam::{Mat4, Vec3};
use sim::route::Route;
use world::route::SPACING;

/// How close to the near veil the camera is carried, metres: before it's near enough to clip the veil away.
const MARGIN_M: f32 = 0.3;

fn frame(route: &Route, at: f64) -> (Vec3, Vec3) {
    let p = route.position(at);
    (Vec3::new(p.x as f32, p.elevation_m as f32, -p.y as f32), Vec3::new(p.heading.cos() as f32, 0.0, -p.heading.sin() as f32))
}

/// The gate whose near half `distance` is in, by where it starts.
pub fn near_half(route: &Route, distance: f64) -> Option<f64> {
    route.gate_at(distance).filter(|&g| route.wrap(distance) - g < SPACING / 2.0)
}

/// The rigid move from gate `gate`'s near veil to its far one, riding on: what's past the near veil maps to the same
/// spot behind the far one, as the route puts a rider once past the gate's middle.
pub fn through(route: &Route, gate: f64) -> Mat4 {
    let ((a, fa), (b, fb)) = (frame(route, gate), frame(route, gate + SPACING));
    let turn = fb.z.atan2(fb.x) - fa.z.atan2(fa.x);
    Mat4::from_translation(b) * Mat4::from_rotation_y(-turn) * Mat4::from_translation(-a)
}

/// The move to carry a camera at `from` through, when its subject at `distance` is in a gate's near half and the
/// camera has come up to that gate's veil, inside its opening.
pub fn carried(route: &Route, distance: f64, from: Vec3) -> Option<Mat4> {
    let gate = near_half(route, distance)?;
    let (at, forward) = frame(route, gate);
    let d = from - at;
    let side = forward.cross(Vec3::Y);
    (d.dot(forward) > -MARGIN_M && d.dot(side).abs() < 6.0 && d.y < 9.0).then(|| through(route, gate))
}

/// `m` moved by `carry`.
pub fn moved(carry: Mat4, t: &zwl::Transform) -> zwl::Transform {
    let [x, y, z] = t.basis;
    let m = Mat4::from_cols(Vec3::from(x).extend(0.0), Vec3::from(y).extend(0.0), Vec3::from(z).extend(0.0), Vec3::from(t.origin).extend(1.0));
    super::avatar::transform(carry * m)
}
