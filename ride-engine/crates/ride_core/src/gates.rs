//! Summit Isle's ways through its gates as the renderer's windows (spec/composites/climb-islands.md).

use glam::Vec3;
use meshes::place::portals::{opening, Gate, Way};

/// How far from a gate the camera looks for one to see into: a little past where its window starts to open.
pub const REACH_M: f64 = render::portal::WINDOW_FAR as f64 + 20.0;

/// The renderer's window for `way`, showing the far side once `ready` (its tiles are in).
pub fn portal(way: &Way, ready: bool) -> render::Portal {
    let at = |g: &Gate| Vec3::new(g.x as f32, g.h as f32, -g.y as f32);
    let along = |g: &Gate, turn: f64| Vec3::new((g.heading + turn).cos() as f32, 0.0, -(g.heading + turn).sin() as f32);
    let (half_width, height) = opening(&way.into);
    // Riders come out of the far gate away from its spur, which its heading runs into; the route rides the gate's
    // metres past the near veil and then behind the far one, so the near veil lands that far behind the far gate.
    let on = along(&way.out, std::f64::consts::PI);
    render::Portal {
        into: (at(&way.into), along(&way.into, 0.0)),
        out: (at(&way.out) - on * world::route::SPACING as f32, on),
        far_gate: at(&way.out),
        half_width: half_width as f32,
        height: height as f32,
        ready,
    }
}
