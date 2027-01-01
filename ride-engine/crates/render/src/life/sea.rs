//! The boats: moored ones rocking at their quays and yachts sailing their circles offshore (moved in life_sea.wgsl),
//! and the boats on the harbours' lanes, placed each frame from the lane stretches the tiles carry. Where a lane's
//! boat is follows from the time and its lane alone: out along the lane, a while at sea, home, a while at its berth.

use std::collections::HashMap;

use glam::{Mat4, Vec2, Vec3};

use super::meshes::{LifeInstance, LifeMesh};

/// life_sea.wgsl's boat path.
pub const BOAT: f32 = 30.0;
/// Under way, a boat gathers speed and slows over this much of its lane.
const EASE_M: f32 = 60.0;

/// One stretch of a lane through a tile (meshes' `SeaLane`).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Stretch {
    /// World x, z of its start and its run to its end.
    pub start: Vec2,
    pub run: Vec2,
    /// Metres along the lane where it starts, the lane's length, and its boat's speed.
    pub s0: f32,
    pub length: f32,
    pub speed: f32,
    pub at_sea: f32,
    pub moored: f32,
    pub phase: f32,
    /// 0 fishing boat, 1 yacht, 2 ferry.
    pub class: u8,
    pub berth: bool,
    pub end: bool,
}

impl Stretch {
    pub fn from_instance(i: &zwl::Instance) -> Stretch {
        let [x, y, z] = i.transform.basis;
        let o = i.transform.origin;
        Stretch {
            start: Vec2::new(o[0], o[2]),
            run: Vec2::new(x[0], x[2]),
            s0: y[0],
            length: y[1],
            speed: y[2],
            at_sea: z[0],
            moored: z[1],
            phase: z[2],
            class: i.variant & 3,
            berth: i.variant & 4 != 0,
            end: i.variant & 8 != 0,
        }
    }
}

/// Where a lane's boat is in its round: metres along the lane, its speed along it (negative coming home), and how far
/// round from facing out it has turned (0 out, 1 home).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct OnLane {
    pub s: f32,
    pub speed: f32,
    pub turned: f32,
}

/// Seconds to run the lane one way, easing in and out.
fn run_time(length: f32, speed: f32) -> f32 {
    let ease = EASE_M.min(length / 4.0);
    (length + 2.0 * ease) / speed
}

/// Metres along and speed `t` seconds into a run of `length` at `speed`, easing over its ends.
fn run(length: f32, speed: f32, t: f32) -> (f32, f32) {
    let ease = EASE_M.min(length / 4.0);
    let total = run_time(length, speed);
    let rise = 2.0 * ease / speed;
    let accel = speed / rise;
    if t < rise {
        (0.5 * accel * t * t, accel * t)
    } else if t < total - rise {
        (ease + speed * (t - rise), speed)
    } else {
        let left = (total - t).max(0.0);
        (length - 0.5 * accel * left * left, accel * left)
    }
}

fn smoothstep(a: f32, b: f32, x: f32) -> f32 {
    let t = ((x - a) / (b - a)).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

/// The lane's boat at time `t` (seconds), from the lane alone.
pub fn on_lane(length: f32, speed: f32, at_sea: f32, moored: f32, phase: f32, t: f64) -> OnLane {
    let one_way = run_time(length, speed);
    let round = 2.0 * one_way + at_sea + moored;
    let tau = ((t + phase as f64).rem_euclid(round as f64)) as f32;
    if tau < one_way {
        let (s, v) = run(length, speed, tau);
        return OnLane { s, speed: v, turned: 0.0 };
    }
    let tau = tau - one_way;
    if tau < at_sea {
        return OnLane { s: length, speed: 0.0, turned: smoothstep(0.3, 0.7, tau / at_sea) };
    }
    let tau = tau - at_sea;
    if tau < one_way {
        let (s, v) = run(length, speed, tau);
        return OnLane { s: length - s, speed: -v, turned: 1.0 };
    }
    let tau = tau - one_way;
    OnLane { s: 0.0, speed: 0.0, turned: 1.0 - smoothstep(0.3, 0.7, tau / moored) }
}

/// A lane boat this stretch draws at `t`: where it stands (its transform) and its velocity, if the boat is on it.
pub fn boat_on(stretch: &Stretch, t: f64, sea_level: f32) -> Option<(Mat4, Vec3)> {
    let at = on_lane(stretch.length, stretch.speed, stretch.at_sea, stretch.moored, stretch.phase, t);
    let len = stretch.run.length();
    let mine = if at.s <= 0.0 {
        stretch.berth
    } else if at.s >= stretch.length {
        stretch.end
    } else {
        at.s >= stretch.s0 && at.s < stretch.s0 + len
    };
    if !mine || len <= 0.0 {
        return None;
    }
    let dir = stretch.run / len;
    let along = (at.s - stretch.s0).clamp(0.0, len);
    let p = stretch.start + dir * along;
    // Bow along the lane (-z forward), turned round for the way home.
    let yaw = (-dir.x).atan2(-dir.y) + at.turned * std::f32::consts::PI;
    let model = Mat4::from_translation(Vec3::new(p.x, sea_level, p.y)) * Mat4::from_rotation_y(yaw);
    Some((model, Vec3::new(dir.x, 0.0, dir.y) * at.speed))
}

/// The instance for a boat: its hull's paint, its phase on the swell, and how it moves (0 moored, 1 under way, 2 round
/// a circle, starting `start` turns round it).
pub fn instance(model: Mat4, pick: f32, phase: f32, mode: f32, start: f32, velocity: Vec3) -> LifeInstance {
    LifeInstance { model: model.to_cols_array_2d(), custom: [pick, phase, mode, start], extra: [BOAT, velocity.x, velocity.y, velocity.z] }
}

/// Where on its circle a yacht placed facing `forward` (world x, z) starts, in turns: the circle lies on its left.
pub fn circle_start(forward: Vec2) -> f32 {
    let f = forward.normalize_or_zero();
    (f.x.atan2(-f.y) / std::f32::consts::TAU).rem_euclid(1.0)
}

/// The lane boats this frame: by model, the buffer each frame's go in, how many and their bounds.
#[derive(Default)]
pub struct Fleet {
    runs: Vec<Run>,
}

type Run = (usize, wgpu::Buffer, u32, [f32; 3], [f32; 3]);

impl Fleet {
    pub fn place(&mut self, device: &wgpu::Device, queue: &wgpu::Queue, by_mesh: HashMap<usize, Vec<LifeInstance>>) {
        self.runs.retain(|f| by_mesh.contains_key(&f.0));
        for (mesh, list) in by_mesh {
            let bytes = bytemuck::cast_slice::<LifeInstance, u8>(&list);
            let (min, max) = list.iter().fold((Vec3::MAX, Vec3::MIN), |(lo, hi), i| {
                let p = Vec3::from_slice(&i.model[3]);
                (lo.min(p - Vec3::splat(20.0)), hi.max(p + Vec3::splat(20.0)))
            });
            match self.runs.iter_mut().find(|f| f.0 == mesh && f.1.size() >= bytes.len() as u64) {
                Some(f) => {
                    queue.write_buffer(&f.1, 0, bytes);
                    (f.2, f.3, f.4) = (list.len() as u32, min.to_array(), max.to_array());
                }
                None => {
                    self.runs.retain(|f| f.0 != mesh);
                    let buffer = device.create_buffer(&wgpu::BufferDescriptor {
                        label: Some("life fleet"),
                        size: (bytes.len() as u64 * 2).max(1024),
                        usage: wgpu::BufferUsages::VERTEX | wgpu::BufferUsages::COPY_DST,
                        mapped_at_creation: false,
                    });
                    queue.write_buffer(&buffer, 0, bytes);
                    self.runs.push((mesh, buffer, list.len() as u32, min.to_array(), max.to_array()));
                }
            }
        }
    }

    pub fn issue(&self, pass: &mut wgpu::RenderPass<'_>, meshes: &[LifeMesh], sees: &dyn Fn([f32; 3], [f32; 3]) -> bool) {
        for (mesh, buffer, count, min, max) in &self.runs {
            if *count == 0 || !sees(*min, *max) {
                continue;
            }
            let m = &meshes[*mesh];
            pass.set_vertex_buffer(0, m.vertices.slice(..));
            pass.set_vertex_buffer(1, buffer.slice(..));
            pass.set_index_buffer(m.indices.slice(..), wgpu::IndexFormat::Uint32);
            crate::stats::count(m.count, *count);
            pass.draw_indexed(0..m.count, 0, 0..*count);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn boats_at_time_t_are_the_same_every_run() {
        let lane = |t| on_lane(3200.0, 4.5, 540.0, 300.0, 812.0, t);
        for t in [0.0, 17.5, 600.0, 1234.5, 86_399.0, 1.0e6] {
            assert_eq!(lane(t), lane(t));
        }
        // The round closes: the berth a round later is the berth now.
        let round = 2.0 * run_time(3200.0, 4.5) as f64 + 840.0;
        for t in [10.0, 900.0, 2000.0] {
            let (a, b) = (lane(t), lane(t + round));
            assert!((a.s - b.s).abs() < 0.05 && (a.turned - b.turned).abs() < 1e-3, "{a:?} {b:?}");
        }
        // Out, at sea, home and at its berth in turn, never off the lane.
        let mut seen = [false; 4];
        for k in 0..4000 {
            let at = lane(k as f64 * 2.0);
            assert!((0.0..=3200.0).contains(&at.s));
            let state = if at.speed > 0.0 { 0 } else if at.speed < 0.0 { 2 } else if at.s > 1600.0 { 1 } else { 3 };
            seen[state] = true;
        }
        assert_eq!(seen, [true; 4]);
    }

    #[test]
    fn a_lane_boat_is_drawn_by_one_stretch() {
        let mk = |s0: f32, x: f32, berth, end| Stretch {
            start: Vec2::new(x, 0.0),
            run: Vec2::new(100.0, 0.0),
            s0,
            length: 300.0,
            speed: 4.0,
            at_sea: 60.0,
            moored: 60.0,
            phase: 0.0,
            class: 0,
            berth,
            end,
        };
        let stretches = [mk(0.0, 0.0, true, false), mk(100.0, 100.0, false, false), mk(200.0, 200.0, false, true)];
        for k in 0..600 {
            let n = stretches.iter().filter(|s| boat_on(s, k as f64 * 0.7, 0.0).is_some()).count();
            assert_eq!(n, 1, "at {}", k as f64 * 0.7);
        }
    }
}
