//! Every rider the ride poses stays on the paved road, faces along it and keeps clear of the others, measured against
//! the road as the world draws it (its curve through each road's samples, three steps a sample); from ZephyrKit's
//! `RoadFollowingTests`.

mod common;
mod group_rig;

use sim::drafting::BIKE_LENGTH_M;
use sim::group::{self, LANE_RANGE};
use sim::physics::RidePhysics;
use sim::route::{RiderPose, Route};
use std::collections::HashMap;
use std::f64::consts::PI;
use world::swift::remainder;

const FOOTPRINT_WIDTH: f64 = 0.5;
/// A rider's centre stays this far inside the paved edge: half the footprint plus a few centimetres.
const EDGE_MARGIN: f64 = 0.3;
/// The most a rider turns from the road's line: a lane change's steer, never more.
const MAX_STEER: f64 = 12.0 * PI / 180.0;
const CELL: f64 = 25.0;

#[derive(Clone, Copy)]
struct Seg {
    ax: f64,
    ay: f64,
    bx: f64,
    by: f64,
    half_width: f64,
}

/// The drawn centre lines of a route's roads, binned for nearest-segment lookups.
struct DrawnRoads {
    cells: HashMap<(i64, i64), Vec<Seg>>,
}

fn keys(min_x: f64, max_x: f64, min_y: f64, max_y: f64) -> Vec<(i64, i64)> {
    let mut out = vec![];
    for i in (min_x / CELL).floor() as i64..=(max_x / CELL).floor() as i64 {
        for j in (min_y / CELL).floor() as i64..=(max_y / CELL).floor() as i64 {
            out.push((i, j));
        }
    }
    out
}

/// The angle between a rider's heading and the road's line, whichever way the road was drawn.
fn steer(heading: f64, road: f64) -> f64 {
    let d = remainder(heading - road, PI).abs();
    d.min(PI - d)
}

impl DrawnRoads {
    /// `steps` 3 is the mesh as drawn; finer, the smooth curve it's drawn from, for the road's direction.
    fn new(route: &Route, steps: usize) -> Self {
        let world = common::aeolia();
        let mut ids: Vec<usize> = route.traversals.iter().map(|t| t.road).collect();
        ids.sort();
        ids.dedup();
        let mut cells: HashMap<(i64, i64), Vec<Seg>> = HashMap::new();
        for id in ids {
            // A gate's portal has no road to draw.
            let Some(road) = world.roads.iter().find(|r| r.id == id) else { continue };
            let line = world::road_curve::dense(&road.samples, steps);
            for i in 0..line.len() - 1 {
                let (a, b) = (line[i], line[i + 1]);
                let along = i as f64 / steps as f64 * Route::SPACING;
                let s = Seg { ax: a.x, ay: a.y, bx: b.x, by: b.y, half_width: road.half_width_at(along) };
                for k in keys(a.x.min(b.x), a.x.max(b.x), a.y.min(b.y), a.y.max(b.y)) {
                    cells.entry(k).or_default().push(s);
                }
            }
        }
        // Each gate's arch stands on a stone threshold running 8 m either side of it (meshes `place::portals`).
        for &g in &route.portals_m {
            for (at, side) in [(g, g - 1.0), (g + Route::SPACING, g + Route::SPACING + 1.0)] {
                let p = route.position(at);
                let (dx, dy) = (p.heading.cos() * 8.0, p.heading.sin() * 8.0);
                let s = Seg { ax: p.x - dx, ay: p.y - dy, bx: p.x + dx, by: p.y + dy, half_width: route.half_width(side) + 2.6 };
                for k in keys(s.ax.min(s.bx), s.ax.max(s.bx), s.ay.min(s.by), s.ay.max(s.by)) {
                    cells.entry(k).or_default().push(s);
                }
            }
        }
        Self { cells }
    }

    /// How far past the paved edge the point lies (negative: inside it), and how far `heading` turns from the line of
    /// the road under it (where roads meet, the one it turns least from).
    fn edge(&self, x: f64, y: f64, heading: f64) -> (f64, f64) {
        let (mut beyond, mut nearest_steer, mut on_steer) = (f64::INFINITY, 0.0, f64::INFINITY);
        for k in keys(x - 6.0, x + 6.0, y - 6.0, y + 6.0) {
            for s in self.cells.get(&k).into_iter().flatten() {
                let (dx, dy) = (s.bx - s.ax, s.by - s.ay);
                let l2 = (dx * dx + dy * dy).max(1e-9);
                let t = (((x - s.ax) * dx + (y - s.ay) * dy) / l2).clamp(0.0, 1.0);
                let off = (x - (s.ax + dx * t)).hypot(y - (s.ay + dy * t)) - s.half_width;
                let st = steer(heading, dy.atan2(dx));
                if off < beyond {
                    beyond = off;
                    nearest_steer = st;
                }
                if off < 0.5 {
                    on_steer = on_steer.min(st);
                }
            }
        }
        (beyond, if on_steer.is_finite() { on_steer } else { nearest_steer })
    }
}

/// The gap between two footprints along the axis that separates them best (negative: they overlap by that much).
fn gap(a: &RiderPose, b: &RiderPose) -> f64 {
    let corners = |p: &RiderPose| {
        let (fx, fy, l, w) = (p.heading.cos(), p.heading.sin(), BIKE_LENGTH_M / 2.0, FOOTPRINT_WIDTH / 2.0);
        [(l, w), (l, -w), (-l, -w), (-l, w)].map(|(u, v)| (p.x + fx * u - fy * v, p.y + fy * u + fx * v))
    };
    let (ca, cb) = (corners(a), corners(b));
    let mut best = f64::NEG_INFINITY;
    for h in [a.heading, a.heading + PI / 2.0, b.heading, b.heading + PI / 2.0] {
        let (ax, ay) = (h.cos(), h.sin());
        let pa: Vec<f64> = ca.iter().map(|c| c.0 * ax + c.1 * ay).collect();
        let pb: Vec<f64> = cb.iter().map(|c| c.0 * ax + c.1 * ay).collect();
        let (mina, maxa) = (pa.iter().cloned().fold(f64::MAX, f64::min), pa.iter().cloned().fold(f64::MIN, f64::max));
        let (minb, maxb) = (pb.iter().cloned().fold(f64::MAX, f64::min), pb.iter().cloned().fold(f64::MIN, f64::max));
        best = best.max((minb - maxa).max(mina - maxb));
    }
    best
}

#[derive(Debug)]
struct Worst {
    off_road: f64,
    off_where: String,
    steer: f64,
    steer_where: String,
    gap: f64,
    gap_where: String,
}

impl Worst {
    fn new() -> Self {
        Self { off_road: f64::NEG_INFINITY, off_where: String::new(), steer: 0.0, steer_where: String::new(), gap: f64::INFINITY, gap_where: String::new() }
    }

    /// `centre` is the route's own line there, whose road the rider faces along; round a turn only the edge holds.
    fn check(&mut self, pose: &RiderPose, route: &Route, d: f64, roads: &DrawnRoads, curve: &DrawnRoads, label: impl Fn() -> String) {
        let (beyond, _) = roads.edge(pose.x, pose.y, pose.heading);
        if beyond > self.off_road {
            self.off_road = beyond;
            self.off_where = label();
        }
        let centre = route.position(d);
        let along = curve.edge(centre.x, centre.y, pose.heading).1;
        if !turning(route, d) && along > self.steer {
            self.steer = along;
            self.steer_where = label();
        }
    }

    fn pair(&mut self, poses: &[RiderPose], riders: &[&sim::group::GroupRider], near: impl Fn(f64) -> bool, label: &str) {
        for i in 0..poses.len() {
            if !near(riders[i].distance) {
                continue;
            }
            for j in i + 1..poses.len() {
                if (riders[j].distance - riders[i].distance).abs() < 4.0 && near(riders[j].distance) {
                    let g = gap(&poses[i], &poses[j]);
                    if g < self.gap {
                        self.gap = g;
                        self.gap_where = format!("{label} riders {}/{}", riders[i].id, riders[j].id);
                    }
                }
            }
        }
    }
}

/// Round a turnaround, or across a junction's corner where one road's ribbon meets the next at an angle.
fn turning(route: &Route, d: f64) -> bool {
    let w = route.wrap(d);
    route.turnarounds_m.iter().any(|t| remainder(w - t, route.length_m()).abs() < 8.0)
        || route.junctions_m.iter().any(|j| remainder(w - j, route.length_m()).abs() < 10.0)
}

/// The route's tightest bends, as route metres: the sharpest turn over 20 m, at least 120 m apart.
fn bends(route: &Route, count: usize) -> Vec<f64> {
    let mut turns: Vec<(f64, f64)> = (0..)
        .map(|k| k as f64 * 5.0)
        .take_while(|d| *d < route.length_m())
        .map(|d| (d, remainder(route.position(d + 10.0).heading - route.position(d - 10.0).heading, 2.0 * PI).abs()))
        .collect();
    turns.sort_by(|a, b| b.1.partial_cmp(&a.1).unwrap());
    let mut out: Vec<f64> = vec![];
    for (d, turn) in turns {
        if turn > 0.5 && out.len() < count && out.iter().all(|o| (o - d).abs() > 120.0) {
            out.push(d);
        }
    }
    out
}

fn all_routes() -> Vec<Route> {
    let world = common::aeolia();
    let mut all = world::route_library::aeolia(world);
    all.extend(world::route_library::climbs(world));
    all
}

/// Every place any rider can stand across the road, every metre of every route, at the edges of the lanes they steer in.
#[test]
fn every_lane_riders_can_take_stays_on_the_road() {
    let mut worst = Worst::new();
    for route in all_routes() {
        let (roads, curve) = (DrawnRoads::new(&route, 3), DrawnRoads::new(&route, 12));
        let mut d = 0.0;
        while d < route.length_m() {
            let lanes = group::lanes(&route, d);
            for lane in [lanes.0, lanes.1, LANE_RANGE.0, LANE_RANGE.1] {
                let pose = route.rider_pose(d, lane, 0.0, 0.0);
                worst.check(&pose, &route, d, &roads, &curve, || format!("{} {} m lane {lane}", route.id, d as i64));
            }
            d += 1.0;
        }
    }
    println!("lanes: {worst:?}");
    assert!(worst.off_road <= -EDGE_MARGIN, "{worst:?}");
    assert!(worst.steer <= MAX_STEER, "{worst:?}");
}

/// The group ridden through each route's tightest bends: everyone on the road, facing along it, never touching.
#[test]
fn the_group_rides_the_tight_bends_on_the_road_and_apart() {
    let mut worst = Worst::new();
    let physics = RidePhysics::new(72.0);
    for route in all_routes() {
        let (roads, curve) = (DrawnRoads::new(&route, 3), DrawnRoads::new(&route, 12));
        for bend in bends(&route, 4) {
            let mut g = group_rig::led(&route, bend - 150.0, 7, 72.0, 260.0, 9);
            let (mut distance, mut speed, dt) = (bend - 150.0, 8.0, 0.05);
            for tick in 0..(50.0 / dt) as usize {
                let grade = route.grade(distance);
                g.step(&route, distance, speed, 220.0, dt);
                speed = physics.advance(speed, 220.0, grade, g.you().draft, dt);
                distance += speed * dt;
                let riders: Vec<_> = g.riders.iter().filter(|r| r.is_on_road).collect();
                let poses: Vec<_> = riders.iter().map(|r| route.rider_pose(r.distance, r.lane, r.lane_speed, r.speed)).collect();
                for (r, p) in riders.iter().zip(&poses) {
                    if (r.distance - bend).abs() < 60.0 {
                        worst.check(p, &route, r.distance, &roads, &curve, || format!("{} bend {} rider {}", route.id, bend as i64, r.id));
                    }
                }
                worst.pair(&poses, &riders, |d| (d - bend).abs() < 60.0, &format!("{} bend {} t {tick}", route.id, bend as i64));
            }
        }
    }
    println!("group: {worst:?}");
    assert!(worst.off_road <= -EDGE_MARGIN, "{worst:?}");
    assert!(worst.steer <= MAX_STEER, "{worst:?}");
    assert!(worst.gap > 0.0, "{worst:?}");
}

/// A group as a still poses it at each tight bend, before it has ridden: on the road and apart.
#[test]
fn a_still_group_stands_on_the_road_and_apart() {
    let mut worst = Worst::new();
    for route in all_routes() {
        let (roads, curve) = (DrawnRoads::new(&route, 3), DrawnRoads::new(&route, 12));
        for bend in bends(&route, 4) {
            for k in 0..=8 {
                let at = bend - 30.0 + k as f64 * 5.0;
                let mut g = group_rig::led(&route, at, 1, 72.0, 250.0, 9);
                g.settle(&route);
                let riders: Vec<_> = g.riders.iter().filter(|r| r.is_on_road).collect();
                let poses: Vec<_> = riders.iter().map(|r| route.rider_pose(r.distance, r.lane, 0.0, 0.0)).collect();
                for (r, p) in riders.iter().zip(&poses) {
                    worst.check(p, &route, r.distance, &roads, &curve, || format!("{} still {} rider {}", route.id, at as i64, r.id));
                }
                worst.pair(&poses, &riders, |_| true, &format!("{} still {}", route.id, at as i64));
            }
        }
    }
    println!("still: {worst:?}");
    assert!(worst.off_road <= -EDGE_MARGIN, "{worst:?}");
    assert!(worst.steer <= MAX_STEER, "{worst:?}");
    assert!(worst.gap > 0.0, "{worst:?}");
}
