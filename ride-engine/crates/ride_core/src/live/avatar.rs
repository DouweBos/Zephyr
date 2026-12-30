//! A rider's pieces as the app's RiderAvatar moves them (app `Ride/World/RiderAvatar.swift`): the body and frame, the
//! wheels rolling, the cranks turning and the legs following the pedals with a two-bone knee. The renderer's dressed
//! riders read the body and the legs' pieces, so these must match the app's for the pose to come out the same.

use glam::{Mat4, Quat, Vec3};

const WHEEL_RADIUS: f32 = 0.34;
const REAR_AXLE: Vec3 = Vec3::new(0.0, 0.34, 0.5);
const FRONT_AXLE: Vec3 = Vec3::new(0.0, 0.34, -0.5);
const BOTTOM_BRACKET: Vec3 = Vec3::new(0.0, 0.27, 0.09);
const CRANK_LENGTH: f32 = 0.17;
const THIGH: f32 = 0.45;
const SHIN: f32 = 0.44;
const HIP: Vec3 = Vec3::new(0.0, 1.065, 0.27);
const CLEAT: Vec3 = Vec3::new(0.0, -0.053, -0.08);
const ANKLE_IN_SHOE: Vec3 = Vec3::new(0.0, 0.05, 0.025);
/// Frames scale about the axles' height over the wheelbase's middle, so the wheels stay 700c.
const SIZE_PIVOT: Vec3 = Vec3::new(0.0, WHEEL_RADIUS, 0.0);
pub const PIECES: usize = 10;

/// What turns from frame to frame: the cranks and the wheels.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Avatar {
    pub frame_scale: f32,
    pub crank: f32,
    pub wheel_angle: f32,
}

impl Avatar {
    pub fn new(frame_scale: f32, crank: f32) -> Self {
        Self { frame_scale, crank, wheel_angle: 0.0 }
    }

    pub fn pedal(&mut self, cadence: f64, speed: f64, dt: f32) {
        self.crank += (cadence / 60.0 * 2.0 * std::f64::consts::PI) as f32 * dt;
        self.wheel_angle -= speed as f32 / WHEEL_RADIUS * dt;
    }

    fn sized(&self, p: Vec3) -> Vec3 {
        SIZE_PIVOT + (p - SIZE_PIVOT) * self.frame_scale
    }

    /// Each piece in the world: body, rear and front wheel, cranks, then thigh, shin and shoe for each leg. `root` is
    /// where the bike meets the road, -z forward, leaned into the bend; the bike's swing is left to the renderer.
    pub fn pieces(&self, root: Mat4) -> [Mat4; PIECES] {
        let s = Vec3::splat(self.frame_scale);
        let mut out = [Mat4::IDENTITY; PIECES];
        out[0] = Mat4::from_scale_rotation_translation(s, Quat::IDENTITY, SIZE_PIVOT * (1.0 - self.frame_scale));
        for (k, axle) in [REAR_AXLE, FRONT_AXLE].into_iter().enumerate() {
            out[1 + k] = Mat4::from_rotation_translation(Quat::from_rotation_x(self.wheel_angle), self.sized(axle));
        }
        out[3] = Mat4::from_scale_rotation_translation(s, Quat::from_rotation_x(-self.crank), self.sized(BOTTOM_BRACKET));
        for leg in 0..2 {
            let angle = self.crank + leg as f32 * std::f32::consts::PI;
            let x = if leg == 0 { 0.1 } else { -0.1 };
            let hip = HIP + Vec3::new(x, 0.0, 0.0);
            // Viewed from the right the cranks turn clockwise: the lower pedal sweeps back.
            let pedal = BOTTOM_BRACKET + Vec3::new(x * 1.05, -angle.cos() * CRANK_LENGTH, angle.sin() * CRANK_LENGTH);
            let (shoe, turn, ankle) = foot(pedal, angle);
            let knee = knee(hip, ankle);
            let scale = Mat4::from_scale(s);
            out[4 + leg * 3] = look_at(self.sized(hip), self.sized(knee)) * scale;
            out[5 + leg * 3] = look_at(self.sized(knee), self.sized(ankle)) * scale;
            out[6 + leg * 3] = Mat4::from_scale_rotation_translation(s, turn, self.sized(shoe));
        }
        out.map(|m| root * m)
    }
}

/// The shoe on a pedal at crank `angle`: cleat on the spindle, toe down 14° at the front of the stroke to 21° at the back.
fn foot(pedal: Vec3, angle: f32) -> (Vec3, Quat, Vec3) {
    let turn = Quat::from_rotation_x(-(0.3 + 0.06 * angle.sin()));
    let shoe = pedal - turn * CLEAT;
    (shoe, turn, shoe + turn * ANKLE_IN_SHOE)
}

/// Knees bend forward: perpendicular to the leg, in the bike's plane, towards -z.
fn knee(hip: Vec3, ankle: Vec3) -> Vec3 {
    let reach = ankle - hip;
    let d = reach.length().min(THIGH + SHIN - 0.005);
    let along = reach.normalize();
    let mut bend = Vec3::new(0.0, -along.z, along.y).normalize();
    if bend.z > 0.0 {
        bend = -bend;
    }
    let a = (THIGH * THIGH - SHIN * SHIN + d * d) / (2.0 * d);
    hip + along * a + bend * (THIGH * THIGH - a * a).max(0.0).sqrt()
}

/// RealityKit's `look(at:from:)`: at `from`, its -z towards `at`, +y up.
pub fn look_at(from: Vec3, at: Vec3) -> Mat4 {
    looking(from, at, Vec3::Y)
}

/// At `from`, its -z towards `at`, `up` as near its +y as it can be.
pub fn looking(from: Vec3, at: Vec3, up: Vec3) -> Mat4 {
    glam::camera::rh::view::look_at_mat4(from, at, up).inverse()
}

pub fn transform(m: Mat4) -> zwl::Transform {
    let c = m.to_cols_array_2d();
    zwl::Transform { basis: [[c[0][0], c[0][1], c[0][2]], [c[1][0], c[1][1], c[1][2]], [c[2][0], c[2][1], c[2][2]]], origin: [c[3][0], c[3][1], c[3][2]] }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_shin_reaches_the_ankle_over_the_pedal() {
        let a = Avatar::new(1.0, 0.7);
        let p = a.pieces(Mat4::IDENTITY);
        for leg in 0..2 {
            let angle = 0.7 + leg as f32 * std::f32::consts::PI;
            let x = if leg == 0 { 0.1 } else { -0.1 };
            let pedal = BOTTOM_BRACKET + Vec3::new(x * 1.05, -angle.cos() * CRANK_LENGTH, angle.sin() * CRANK_LENGTH);
            let ankle = p[5 + leg * 3].transform_point3(Vec3::new(0.0, 0.0, -SHIN));
            assert!(ankle.distance(foot(pedal, angle).2) < 0.01, "{ankle} leg {leg}");
            // The cleat on the shoe lands on the pedal, as the renderer reads the crank back from it.
            assert!(p[6 + leg * 3].transform_point3(CLEAT).distance(pedal) < 1e-5);
        }
        assert!(p[4].transform_point3(Vec3::new(0.0, 0.0, -THIGH)).distance(p[5].w_axis.truncate()) < 0.01);
    }

    #[test]
    fn a_bigger_frame_keeps_its_wheels_on_the_road() {
        let p = Avatar::new(1.08, 0.0).pieces(Mat4::IDENTITY);
        assert!((p[1].w_axis.y - WHEEL_RADIUS).abs() < 1e-6 && (p[1].w_axis.z - REAR_AXLE.z * 1.08).abs() < 1e-6);
        assert!((p[0].x_axis.x - 1.08).abs() < 1e-6);
    }
}
