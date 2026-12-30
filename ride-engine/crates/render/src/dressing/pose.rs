//! rider_pose.gd: moves a rider each frame from the riding pose its body was baked in. The legs follow the app's
//! thighs, shins and shoes, the hips rock with the stroke and the bike a little with them, and out of the saddle the
//! bike swings under the rider while the hips come forward; sprinting, the hips rise over the saddle's nose, the back
//! goes flat and the hands drop into the hooks.

use std::collections::HashMap;
use std::f32::consts::PI;

use glam::{Mat3, Mat4, Quat, Vec3};

use super::skeleton::{basis, origin, transform, Skeleton};

const FIRST_LEG: usize = 4;
const SHIN_LENGTH: f32 = 0.44;
const BOTTOM_BRACKET: Vec3 = Vec3::new(0.0, 0.27, 0.09);
/// Frames scale about the axles' height over the wheelbase's middle (the app's RiderAvatar.sizePivot).
const SIZE_PIVOT: Vec3 = Vec3::new(0.0, 0.34, 0.0);
const STAND_SHIFT: Vec3 = Vec3::new(0.0, 0.09, -0.2);
const STAND_PITCH: f32 = -4.0 * PI / 180.0;
const SPRINT_FORWARD: f32 = 0.12;
const SPRINT_LEG: f32 = 0.995;
const SPRINT_BACK: f32 = 8.0 * PI / 180.0;
const SPRINT_REACH: f32 = 0.82;
const SPRINT_ELBOWS: f32 = 0.6;
/// Seated, the bike rocks a little under the hips' sway, so rider and bike move together.
const SEATED_ROCK: f32 = 2.0 * PI / 180.0;
const ROCK: f32 = 8.0 * PI / 180.0;
const SPRINT_ROCK: f32 = 15.0 * PI / 180.0;
const FOLLOW: f32 = 0.25;
const HOOD_TOP: Vec3 = Vec3::new(0.19, 0.905, -0.462);
const HOOK: Vec3 = Vec3::new(0.19, 0.75, -0.43);
const CRANK: f32 = 0.17;
/// In the shoe's space (RiderAvatar.foot): the pedal's spindle under the cleat, and the ball of the foot.
pub const CLEAT: Vec3 = Vec3::new(0.0, -0.053, -0.08);
const BALL: Vec3 = Vec3::new(0.0, -0.025, -0.115);
const ANKLE_LOW: Vec3 = Vec3::new(0.0, 0.129, 0.07);
const FOREARM_ROLL: f32 = 0.6;
const SWAY: f32 = 1.5 * PI / 180.0;
const BONES: [&str; 16] = [
    "upperarm_l", "lowerarm_l", "hand_l", "upperarm_r", "lowerarm_r", "hand_r", "thigh_l", "calf_l", "foot_l", "ball_l",
    "thigh_r", "calf_r", "foot_r", "ball_r", "pelvis", "head",
];

/// The app's frame sizing: a scale about the pivot.
pub fn sizing(size: f32) -> Mat4 {
    transform(Mat3::from_diagonal(Vec3::splat(size)), SIZE_PIVOT * (1.0 - size))
}

fn smoothstep(x: f32) -> f32 {
    let t = x.clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

fn rotation(axis: Vec3, angle: f32) -> Mat3 {
    Mat3::from_axis_angle(axis, angle)
}

fn about(pivot: Vec3, turn: Mat3) -> Mat4 {
    Mat4::from_translation(pivot) * Mat4::from_mat3(turn) * Mat4::from_translation(-pivot)
}

pub struct RiderPose {
    bones: HashMap<&'static str, usize>,
    rest: HashMap<&'static str, Mat4>,
    lengths: HashMap<String, f32>,
    bottom_bracket: Vec3,
    ankle_low: Vec3,
    pub unsize: Mat4,
    drops: [Mat4; 2],
    sprint_shift: Vec3,
    sprint_pitch: f32,
    pub last_crank: f32,
}

fn side_index(side: &str) -> usize {
    usize::from(side == "r")
}

impl RiderPose {
    pub fn new(skeleton: &Skeleton, size: f32) -> RiderPose {
        let mut bones = HashMap::new();
        let mut rest = HashMap::new();
        for name in BONES {
            let b = skeleton.find(name);
            bones.insert(name, b);
            rest.insert(name, skeleton.global_rest(b));
        }
        let at = |name: &str| origin(&rest[name]);
        let mut lengths = HashMap::new();
        for [a, b, c] in [["thigh", "calf", "foot"], ["upperarm", "lowerarm", "hand"]] {
            for side in ["l", "r"] {
                let (pa, pb, pc) = (at(&format!("{a}_{side}")), at(&format!("{b}_{side}")), at(&format!("{c}_{side}")));
                lengths.insert(format!("{a}_{side}"), pa.distance(pb));
                lengths.insert(format!("{b}_{side}"), pb.distance(pc));
            }
        }
        let scale = basis(&sizing(size));
        let drops = ["l", "r"].map(|side| {
            let sign = if side == "l" { -1.0 } else { 1.0 };
            let (hood_at, hood) = hood(sign);
            let (hook_at, hook) = hook(sign);
            let r = rest[if side == "l" { "hand_l" } else { "hand_r" }];
            let turn = hook * hood.inverse();
            transform(turn * basis(&r), origin(&r) + scale * (hook_at - hood_at))
        });
        let mut pose = RiderPose {
            bones,
            rest,
            lengths,
            bottom_bracket: sizing(size).transform_point3(BOTTOM_BRACKET),
            ankle_low: ANKLE_LOW * size,
            unsize: sizing(size).inverse(),
            drops,
            sprint_shift: Vec3::ZERO,
            sprint_pitch: 0.0,
            last_crank: 0.0,
        };
        pose.solve_sprint(size);
        pose
    }

    fn rest_of(&self, name: &str) -> Mat4 {
        self.rest[name]
    }

    fn len(&self, name: &str) -> f32 {
        self.lengths[name]
    }

    /// The right crank's angle as the app turns it: 0 at the bottom, pi at the top.
    fn crank(&self, to_body: Mat4, pieces: &[Mat4]) -> f32 {
        let d = to_body.transform_point3(pieces[FIRST_LEG + 2].transform_point3(CLEAT)) - self.bottom_bracket;
        d.z.atan2(-d.y)
    }

    /// Poses `skeleton` for this frame and swings `pieces` (the app's, in the world) under a standing rider.
    pub fn pose(&mut self, skeleton: &mut Skeleton, pieces: &mut [Mat4], standing: f32, sprint: f32) {
        if pieces.len() < FIRST_LEG + 6 {
            return;
        }
        skeleton.reset();
        let s = smoothstep(standing);
        let k = smoothstep(sprint);
        let a = self.crank((pieces[0] * self.unsize).inverse(), pieces);
        self.last_crank = a;
        let roll = -a.sin() * (SEATED_ROCK * (1.0 - s) + (ROCK + (SPRINT_ROCK - ROCK) * k) * s);
        rock(pieces, self.unsize, roll);
        let mut hips = self.rest_of("pelvis");
        let pivot = (origin(&self.rest_of("thigh_l")) + origin(&self.rest_of("thigh_r"))) / 2.0;
        let pitch = rotation(Vec3::X, (STAND_PITCH + (self.sprint_pitch - STAND_PITCH) * k) * s);
        hips = about(pivot, pitch) * hips;
        hips.w_axis += (STAND_SHIFT.lerp(self.sprint_shift, k) * s).extend(0.0);
        let lean = -roll * (1.0 - FOLLOW) + -a.sin() * SWAY * (1.0 - s);
        hips = Mat4::from_mat3(rotation(Vec3::Z, lean)) * hips;
        skeleton.set_global_pose(self.bones["pelvis"], hips);
        // The head keeps its line on the road whatever the bike and hips do.
        let head = skeleton.global_pose(self.bones["head"]);
        skeleton.set_global_pose(self.bones["head"], transform(rotation(Vec3::Z, -roll) * basis(&self.rest_of("head")), origin(&head)));
        for side in ["l", "r"] {
            self.arm(skeleton, side, k * s);
        }
        let to_body = (pieces[0] * self.unsize).inverse();
        for leg in 0..2 {
            self.leg(skeleton, to_body, pieces, leg);
        }
    }

    fn arm(&self, skeleton: &mut Skeleton, side: &str, low: f32) {
        let (upper, lower, hand_bone) = (format!("upperarm_{side}"), format!("lowerarm_{side}"), format!("hand_{side}"));
        let shoulder = origin(&skeleton.global_pose(self.bones[upper.as_str()]));
        let mut hand = self.rest_of(&hand_bone);
        if low > 0.0 {
            hand = interpolate(hand, self.drops[side_index(side)], low);
        }
        let mid = (origin(&self.rest_of(&upper)) + origin(&hand)) / 2.0;
        let out = Vec3::new(SPRINT_ELBOWS * low * if side == "l" { -1.0 } else { 1.0 }, 0.0, 0.0);
        let elbow = two_bone(shoulder, origin(&hand), self.len(&upper), self.len(&lower), origin(&self.rest_of(&lower)) - mid + out);
        self.aim(skeleton, &upper, &lower, shoulder, elbow);
        self.aim(skeleton, &lower, &hand_bone, elbow, origin(&hand));
        if low > 0.0 {
            self.roll_forearm(skeleton, &lower, &hand_bone, basis(&hand));
        }
        skeleton.set_global_pose(self.bones[hand_bone.as_str()], hand);
    }

    fn roll_forearm(&self, skeleton: &mut Skeleton, lower: &str, hand_bone: &str, hand: Mat3) {
        let b = self.bones[lower];
        let fore = skeleton.global_pose(b);
        let now = Quat::from_mat3(&(orthonormal(basis(&fore)).inverse() * orthonormal(hand)));
        let was = Quat::from_mat3(&(orthonormal(basis(&self.rest_of(lower))).inverse() * orthonormal(basis(&self.rest_of(hand_bone)))));
        let twist = wrap(2.0 * (now.y.atan2(now.w) - was.y.atan2(was.w)));
        skeleton.set_global_pose(b, transform(basis(&fore) * rotation(Vec3::Y, twist * FOREARM_ROLL), origin(&fore)));
    }

    fn solve_sprint(&mut self, size: f32) {
        let pivot = (origin(&self.rest_of("thigh_l")) + origin(&self.rest_of("thigh_r"))) / 2.0;
        let centre = self.bottom_bracket + self.ankle_low;
        let leg = (self.len("thigh_l") + self.len("calf_l")).min(self.len("thigh_r") + self.len("calf_r"));
        let dz = pivot.z - SPRINT_FORWARD * size - centre.z;
        let reach = SPRINT_LEG * leg - CRANK * size;
        let rise = centre.y + (reach * reach - dz * dz).max(0.0).sqrt() - pivot.y;
        self.sprint_shift = Vec3::new(0.0, rise.clamp(0.03, 0.15), -SPRINT_FORWARD * size);
        let arm = self.len("upperarm_l") + self.len("lowerarm_l");
        let shoulder = origin(&self.rest_of("upperarm_l"));
        for deg in 0..46 {
            let p = -(deg as f32).to_radians();
            let back = rotation(Vec3::X, p) * (shoulder - pivot);
            let at = pivot + self.sprint_shift + back;
            self.sprint_pitch = p;
            if back.y.atan2(-back.z) <= SPRINT_BACK && at.distance(origin(&self.drops[0])) <= SPRINT_REACH * arm {
                break;
            }
        }
    }

    fn leg(&self, skeleton: &mut Skeleton, to_body: Mat4, pieces: &[Mat4], leg: usize) {
        let side = if leg == 0 { "r" } else { "l" };
        let (thigh, shin, shoe) = (pieces[FIRST_LEG + leg * 3], pieces[FIRST_LEG + leg * 3 + 1], pieces[FIRST_LEG + leg * 3 + 2]);
        let app_hip = to_body.transform_point3(origin(&thigh));
        let app_knee = to_body.transform_point3(origin(&shin));
        let ankle = to_body.transform_point3(shin.transform_point3(Vec3::new(0.0, 0.0, -SHIN_LENGTH)));
        let (t, c, f, b) = (format!("thigh_{side}"), format!("calf_{side}"), format!("foot_{side}"), format!("ball_{side}"));
        let hip = origin(&skeleton.global_pose(self.bones[t.as_str()]));
        let knee = two_bone(hip, ankle, self.len(&t), self.len(&c), app_knee - app_hip);
        self.aim(skeleton, &t, &c, hip, knee);
        self.aim(skeleton, &c, &f, knee, ankle);
        self.aim(skeleton, &f, &b, ankle, to_body.transform_point3(shoe.transform_point3(BALL)));
    }

    fn aim(&self, skeleton: &mut Skeleton, bone: &str, child: &str, from: Vec3, to: Vec3) {
        let r = self.rest_of(bone);
        let was = (origin(&self.rest_of(child)) - origin(&r)).normalize();
        let turn = Quat::from_rotation_arc(was, (to - from).normalize());
        skeleton.set_global_pose(self.bones[bone], transform(Mat3::from_quat(turn) * basis(&r), from));
    }
}

/// Swings every piece of the bike about the line its tyres touch the road along.
fn rock(pieces: &mut [Mat4], unsize: Mat4, roll: f32) {
    if roll.abs() < 1e-6 {
        return;
    }
    let frame = pieces[0];
    let pivot = origin(&(frame * unsize));
    let m = about(pivot, rotation(frame.z_axis.truncate().normalize(), roll));
    for p in pieces.iter_mut() {
        *p = m * *p;
    }
}

fn orthonormal(b: Mat3) -> Mat3 {
    let x = b.x_axis.normalize();
    let y = (b.y_axis - x * x.dot(b.y_axis)).normalize();
    let z = x.cross(y) * b.z_axis.dot(x.cross(y)).signum();
    Mat3::from_cols(x, y, z)
}

fn wrap(a: f32) -> f32 {
    (a + PI).rem_euclid(2.0 * PI) - PI
}

/// Godot's Transform3D.interpolate_with: rotation slerped, scale and origin lerped.
fn interpolate(a: Mat4, b: Mat4, t: f32) -> Mat4 {
    let (sa, ra, ta) = a.to_scale_rotation_translation();
    let (sb, rb, tb) = b.to_scale_rotation_translation();
    Mat4::from_scale_rotation_translation(sa.lerp(sb, t), ra.slerp(rb, t), ta.lerp(tb, t))
}

fn frame(along: Vec3, across: Vec3) -> Mat3 {
    let x = along.normalize();
    let y = (across - x * across.dot(x)).normalize();
    Mat3::from_cols(x, y, x.cross(y))
}

/// The hand on the 56 cm frame's hood as make_rider.py baked it: where its wrist goes and its frame.
fn hood(sign: f32) -> (Vec3, Mat3) {
    let along = Vec3::new(sign * 0.12, -0.22, -1.0).normalize();
    let a = 35f32.to_radians();
    let across = Vec3::new(-sign * a.cos(), a.sin(), 0.0);
    let f = frame(along, across);
    let mut palm = f.z_axis * sign;
    if palm.y > 0.0 {
        palm = -palm;
    }
    (Vec3::new(sign * HOOD_TOP.x, HOOD_TOP.y, HOOD_TOP.z) - palm * 0.02 - along * 0.05, f)
}

/// The hand in the drop's hook, pointing down and in round the bar.
fn hook(sign: f32) -> (Vec3, Mat3) {
    let across = Vec3::new(0.0, 0.4, -0.92).normalize();
    let f = frame(Vec3::new(-sign * 0.3, -0.92, -0.4), across);
    let palm = -f.z_axis * sign;
    (Vec3::new(sign * HOOK.x, HOOK.y, HOOK.z) - f.x_axis * 0.065 - palm * 0.025, f)
}

fn two_bone(start: Vec3, end: Vec3, a: f32, b: f32, bend: Vec3) -> Vec3 {
    let d = start.distance(end).min(a + b - 0.002);
    let along = (end - start).normalize();
    let side = (bend - along * bend.dot(along)).normalize();
    let x = (a * a - b * b + d * d) / (2.0 * d);
    start + along * x + side * (a * a - x * x).max(0.0).sqrt()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn look(from: Vec3, at: Vec3) -> Mat4 {
        glam::camera::rh::view::look_at_mat4(from, at, Vec3::Y).inverse()
    }

    /// RiderAvatar's pieces at crank `a` on a bike standing at the origin, -z forward: body, wheels, cranks, then
    /// thigh, shin and shoe for each leg (the shoes' cleats on the pedals, the shins reaching their ankles).
    fn pieces(a: f32) -> Vec<Mat4> {
        let mut out = vec![Mat4::IDENTITY; 10];
        for leg in 0..2 {
            let angle = a + leg as f32 * PI;
            let x = if leg == 0 { 0.1 } else { -0.1 };
            let pedal = BOTTOM_BRACKET + Vec3::new(x * 1.05, -angle.cos() * CRANK, angle.sin() * CRANK);
            let shoe = pedal - CLEAT;
            let ankle = shoe + Vec3::new(0.0, 0.05, 0.025);
            let hip = Vec3::new(x, 1.065, 0.27);
            let knee = (hip + ankle) / 2.0 + Vec3::new(0.0, 0.0, -0.2);
            out[4 + leg * 3] = look(hip, knee);
            out[5 + leg * 3] = Mat4::from_translation(knee) * Mat4::from_quat(Quat::from_rotation_arc(Vec3::NEG_Z, (ankle - knee).normalize())) * Mat4::from_scale(Vec3::splat(SHIN_LENGTH / knee.distance(ankle)));
            out[6 + leg * 3] = Mat4::from_translation(shoe);
        }
        out
    }

    fn rider() -> Option<(Skeleton, RiderPose)> {
        let library = assets::Library::from_dir(concat!(env!("CARGO_MANIFEST_DIR"), "/../../../world/assets"));
        let model = library.model("generated/rider/rider_0.glb")?;
        let skeleton = Skeleton::new(&model, model.skins.first()?);
        let pose = RiderPose::new(&skeleton, 1.0);
        Some((skeleton, pose))
    }

    /// The bike's roll (radians, about its forward axis) and the hips' sideways shift in the world (metres).
    fn sway(standing: f32, a: f32) -> (f32, f32) {
        let (mut skeleton, mut pose) = rider().expect("world/assets has the rider");
        let mut p = pieces(a);
        pose.pose(&mut skeleton, &mut p, standing, 0.0);
        let up = p[0].transform_vector3(Vec3::Y);
        let roll = up.x.atan2(up.y);
        let hips = (p[0] * pose.unsize).transform_point3(origin(&skeleton.global_pose(pose.bones["pelvis"])));
        (roll, hips.x)
    }

    #[test]
    fn the_bike_rocks_under_a_swaying_rider() {
        for standing in [0.0, 1.0] {
            let (roll, hips) = sway(standing, PI / 2.0);
            let (back, hips_back) = sway(standing, -PI / 2.0);
            // As the hips swing to one side the bike leans that way under them, and back with the other stroke.
            assert!(hips.abs() > 0.005 && hips.signum() == hips_back.signum() * -1.0, "{standing}: hips {hips} {hips_back}");
            assert!(roll.abs() > 0.5f32.to_radians(), "{standing}: the bike stays upright ({roll}) as the hips sway {hips}");
            assert!(roll.signum() == back.signum() * -1.0, "{standing}: {roll} {back}");
            assert!(roll.signum() == hips.signum(), "{standing}: the bike leans away from the hips ({roll}, {hips})");
        }
    }
}
