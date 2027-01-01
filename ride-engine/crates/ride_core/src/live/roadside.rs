//! The roadside cameras (app `RideCameraRig.roadside`): set up ahead where the rider stays in sight all the way in,
//! on the outside of a bend or across the road from the last, zooming to keep the rider the same size.

use super::camera::{right_of, world, CameraRig, Ground, Shot, Spot, Subject, UP, ease};
use super::posture::curvature;
use glam::Vec3;
use sim::route::Route;

/// Cameras stand this far ahead, the furthest the road keeps them in sight; the rider passes this far before the next.
const LEADS: [f64; 4] = [60.0, 45.0, 32.0, 22.0];
const PASS_M: f64 = 14.0;

impl CameraRig {
    pub(super) fn roadside(&mut self, s: &Subject, dt: f32, ground: Ground) -> Shot {
        let rider = s.position + UP;
        let stale = self.spot.is_none_or(|spot| s.distance > spot.distance + PASS_M || s.distance < spot.distance - 120.0);
        if stale {
            self.spot = Some(self.next_spot(s, ground));
        }
        let at = self.spot.map(|s| s.at).unwrap_or(rider);
        let range = at.distance(rider);
        let wanted = (2.0 * (2.6 / range.max(1.0)).atan() * 180.0 / std::f32::consts::PI).clamp(8.0, 50.0);
        let fov = self.zoom.map_or(wanted, |z| z + (wanted - z) * ease(dt, 5.0));
        self.zoom = Some(fov);
        Shot { from: at, look: rider, up: UP, field_of_view: fov }
    }

    pub fn next_spot(&self, s: &Subject, ground: Ground) -> Spot {
        let route = s.route;
        let last_side = self.spot.map_or(-1.0, |s| s.side);
        for lead in LEADS {
            let distance = s.distance + lead;
            // A spot past a gate would stand on the far island.
            if !(route.is_loop || distance < route.length_m() - 2.0) || route.gate_between(s.distance - 10.0, distance + 10.0).is_some() {
                continue;
            }
            let curve = curvature(route, distance - lead / 2.0, 6.0);
            // Outside the bend (positive curvature turns left, so the outside is right); on a straight, across the road.
            let preferred: f32 = if curve.abs() > 0.004 { if curve > 0.0 { 1.0 } else { -1.0 } } else { -last_side };
            for side in [preferred, -preferred] {
                let at = spot_point(route, distance, side, ground);
                let step = (lead / 6.0).max(4.0);
                let mut d = s.distance;
                let mut seen = true;
                while d < distance - 8.0 {
                    if !in_sight(at, world(route.position(d), 1.0), route, s.distance, distance, ground) {
                        seen = false;
                        break;
                    }
                    d += step;
                }
                if seen {
                    return Spot { distance, side, at };
                }
            }
        }
        // Nowhere keeps the rider in sight long: a close camera just ahead on the verge.
        let distance = s.distance + 12.0;
        Spot { distance, side: -last_side, at: spot_point(route, distance, -last_side, ground) }
    }
}

fn spot_point(route: &Route, distance: f64, side: f32, ground: Ground) -> Vec3 {
    let p = route.position(distance);
    let mut at = world(p, 0.0) + right_of(p.heading) * side * (route.half_width(distance) - 0.4) as f32;
    at.y = at.y.max(ground(at.x, at.z)) + 1.6;
    at
}

/// The line from `a` to `b` stays over the ground and over the road between those distances, so nothing stands between.
fn in_sight(a: Vec3, b: Vec3, route: &Route, from: f64, to: f64, ground: Ground) -> bool {
    let mut road = vec![];
    let mut d = from - 10.0;
    while d <= to + 10.0 {
        let p = route.position(d);
        road.push(glam::Vec2::new(p.x as f32, -p.y as f32));
        d += 4.0;
    }
    let corridor = (route.half_width((from + to) / 2.0) + 5.0) as f32;
    (1..10).all(|k| {
        let p = a + (b - a) * (k as f32 / 10.0);
        let flat = glam::Vec2::new(p.x, p.z);
        ground(p.x, p.z) <= p.y - 0.4 && road.iter().any(|r| r.distance(flat) <= corridor)
    })
}
