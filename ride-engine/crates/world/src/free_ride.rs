//! A free ride: an open road that grows at each junction the way the rider chose to turn, and where one stopped so
//! the next carries on from there (ZephyrKit's former `FreeRide` and `FreeRideSpot`).

use crate::road::{Junction, Traversal};
use crate::route::{Route, RouteStyle};
use crate::segments::SegmentKind;
use crate::world_map::{Turn, WorldMap};

pub const ROUTE_ID: &str = "free-ride";
/// Roads are added this far before the rider reaches the end of the known road.
pub const LOOKAHEAD_M: f64 = 400.0;
/// How much of each way on a turn card draws.
pub const CARD_SHAPE_M: f64 = 250.0;
/// Within this of straight ahead a way on is straight on.
const STRAIGHT_RAD: f64 = 0.5;

/// What growing a free ride's road did.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Growth {
    Same,
    Grew,
    /// The way on led onto ground that isn't on the device: the road turns back at the junction.
    TurnedRound,
}

#[derive(Clone, Debug)]
pub struct FreeRide {
    pub traversals: Vec<Traversal>,
    pub route: Route,
    /// The turn taken at the next junction; changeable until the rider gets there.
    pub turn: Turn,
}

fn road(world: &WorldMap, traversals: &[Traversal]) -> Route {
    let mut route = world.route(ROUTE_ID, "Free ride", RouteStyle::Hills, traversals, false);
    route.traversals = traversals.to_vec();
    route
}

impl FreeRide {
    pub fn new(world: &WorldMap, start: Traversal) -> Self {
        Self { traversals: vec![start], route: road(world, &[start]), turn: Turn::Straight }
    }

    /// The road a free ride had taken when its checkpoint was written, to resume it at the same place.
    pub fn resumed(world: &WorldMap, traversals: &[Traversal]) -> Self {
        let first = traversals.first().copied().unwrap_or(Traversal { road: world.roads[0].id, forward: true });
        let mut ride = Self::new(world, first);
        if traversals.len() > 1 {
            ride.traversals = traversals.to_vec();
            ride.route = road(world, traversals);
        }
        ride
    }

    /// Where the road ahead ends, so the HUD can count down to the junction.
    pub fn metres_to_junction(&self, distance_m: f64) -> f64 {
        self.route.length_m() - distance_m
    }

    pub fn next_junction<'w>(&self, world: &'w WorldMap) -> Option<&'w Junction> {
        self.traversals.last().and_then(|&t| world.junction(world.end(t)))
    }

    /// Adds the next road once the rider is within `LOOKAHEAD_M` of the junction. Returns whether the road grew.
    pub fn extend_if_needed(&mut self, world: &WorldMap, distance_m: f64) -> bool {
        self.extend_within(world, distance_m, |_| true) != Growth::Same
    }

    /// `extend_if_needed`, taking the way on only onto ground that's on the device: one that isn't turns the rider
    /// round at the junction, back along the road they came, which they've just ridden (spec/composites/world-tiles.md).
    pub fn extend_within(&mut self, world: &WorldMap, distance_m: f64, on_device: impl Fn(Traversal) -> bool) -> Growth {
        let Some(&last) = self.traversals.last() else { return Growth::Same };
        if self.route.length_m() - distance_m >= LOOKAHEAD_M {
            return Growth::Same;
        }
        let next = world.next(last, self.turn);
        let (next, growth) = if on_device(next) { (next, Growth::Grew) } else { (Traversal { road: last.road, forward: !last.forward }, Growth::TurnedRound) };
        self.traversals.push(next);
        self.turn = Turn::Straight;
        self.route = road(world, &self.traversals);
        growth
    }

    /// Every way the rider may take at the next junction, for fetching their ground ahead of them.
    pub fn ways_ahead(&self, world: &WorldMap) -> Vec<Traversal> {
        let Some(&last) = self.traversals.last() else { return vec![] };
        let mut ways: Vec<Traversal> = [Turn::Left, Turn::Straight, Turn::Right].iter().map(|&t| world.next(last, t)).collect();
        ways.dedup();
        ways.sort_by_key(|t| (t.road, t.forward));
        ways.dedup();
        ways
    }

    /// Where on the island the rider is, `distance_m` into this free ride.
    pub fn spot(&self, world: &WorldMap, distance_m: f64) -> Spot {
        let passed = self.route.junctions_m.iter().filter(|&&j| j <= distance_m).count();
        let index = passed.min(self.traversals.len() - 1);
        let along = distance_m - if index == 0 { 0.0 } else { self.route.junctions_m[index - 1] };
        // In a gate, the next ride starts on the far side's road.
        if world.portal(self.traversals[index].road).is_some() {
            if let Some(&after) = self.traversals.get(index + 1) {
                return Spot::new(after, 0.0);
            }
        }
        Spot::new(self.traversals[index], along)
    }

    /// The junction the turn cards are for, `distance_m` in: the nearest one ahead whose way on is already laid
    /// (locked, as the rider chose it), else the one at the end of the road, still to choose.
    pub fn turn_choice<'w>(&self, world: &'w WorldMap, distance_m: f64) -> Option<TurnChoice<'w>> {
        let n = self.traversals.len();
        let laid = self.route.junctions_m.iter().position(|&j| j > distance_m).filter(|&k| k + 1 < n);
        let (k, to_junction_m, locked) = match laid {
            Some(k) => (k, self.route.junctions_m[k] - distance_m, true),
            None => (n.checked_sub(1)?, self.metres_to_junction(distance_m), false),
        };
        let arriving = self.traversals[k];
        let taken = if locked { self.traversals[k + 1] } else { world.next(arriving, self.turn) };
        let branches = branches(world, arriving);
        let chosen = branches.iter().position(|b| b.traversal == taken)?;
        Some(TurnChoice { junction: world.junction(world.end(arriving))?, to_junction_m, branches, chosen, locked })
    }

    /// The road the next turn would take, its first 60 samples, for the minimap to show; none through a gate, whose
    /// far side is another island.
    pub fn turn_road(&self, world: &WorldMap) -> Vec<crate::road::RoadSample> {
        let Some(&last) = self.traversals.last() else { return vec![] };
        let next = world.next(last, self.turn);
        if world.portal(next.road).is_some() {
            return vec![];
        }
        world.samples(next).into_iter().take(60).collect()
    }
}

/// Where a free ride stopped: the road it was on, which way, and how far along.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Spot {
    pub traversal: Traversal,
    pub metres: f64,
}

impl Spot {
    pub fn new(traversal: Traversal, metres: f64) -> Self {
        Self { traversal, metres: metres.max(0.0) }
    }

    /// Market Square, heading up Market Lane along the brook towards Heuvelland: where free rides start by default.
    pub fn market_square(world: &WorldMap) -> Self {
        let road = world.roads.iter().find(|r| r.name == "Market Lane").unwrap_or(&world.roads[0]);
        Self::new(Traversal { road: road.id, forward: road.from == "market" }, 0.0)
    }

    pub fn road_name<'w>(&self, world: &'w WorldMap) -> Option<&'w str> {
        world.roads.get(self.traversal.road).map(|r| r.name.as_str())
    }

    /// A free ride from here, and how far along its first road the rider starts: never on the junction itself, so
    /// the first turn can still be chosen.
    pub fn free_ride(&self, world: &WorldMap) -> (FreeRide, f64) {
        let ride = FreeRide::new(world, self.traversal);
        let start = self.metres.min((ride.route.length_m() - LOOKAHEAD_M - 50.0).max(0.0));
        (ride, start)
    }
}

/// A junction coming up as its turn cards show it.
#[derive(Clone, Debug)]
pub struct TurnChoice<'w> {
    pub junction: &'w Junction,
    pub to_junction_m: f64,
    /// Left to right.
    pub branches: Vec<Branch>,
    pub chosen: usize,
    /// The way on is laid already: the rider is within `LOOKAHEAD_M` of it.
    pub locked: bool,
}

/// One way on at a junction, as its card shows it.
#[derive(Clone, Debug, PartialEq)]
pub struct Branch {
    pub traversal: Traversal,
    /// The turn that takes it.
    pub turn: Turn,
    /// How far it bends off the road arriving, radians, positive to the left.
    pub angle: f64,
    pub road: String,
    /// The junction at its far end: a village, a crossroads or a climb's top.
    pub towards: Option<String>,
    /// A timed climb or sprint starting along it.
    pub segment: Option<(String, SegmentKind)>,
    /// Its first `CARD_SHAPE_M`, metres from the junction as `[right, ahead]` of the road arriving.
    pub shape: Vec<[f64; 2]>,
}

/// The ways a turn can take at the end of `arriving`, left to right; a dead end's only way is back.
pub fn branches(world: &WorldMap, arriving: Traversal) -> Vec<Branch> {
    let angles = world.ways_on(arriving);
    let mut out: Vec<Branch> = vec![];
    for turn in [Turn::Left, Turn::Straight, Turn::Right] {
        let t = world.next(arriving, turn);
        let angle = angles.iter().find(|a| a.0 == t).map_or(std::f64::consts::PI, |a| a.1);
        match out.iter_mut().find(|b| b.traversal == t) {
            // Straight on keeps a way that hardly bends; otherwise the turn it bends towards does.
            Some(b) if turn == Turn::Straight && angle.abs() < STRAIGHT_RAD => b.turn = Turn::Straight,
            Some(b) if turn == Turn::Right && angle < -STRAIGHT_RAD => b.turn = Turn::Right,
            Some(_) => {}
            None => out.push(branch(world, arriving, t, turn, angle)),
        }
    }
    out.sort_by(|a, b| b.angle.total_cmp(&a.angle));
    out
}

fn branch(world: &WorldMap, arriving: Traversal, t: Traversal, turn: Turn, angle: f64) -> Branch {
    if let Some(portal) = world.portal(t.road) {
        return through_gate(world, t, turn, angle, &portal.name);
    }
    let road = &world.roads[t.road];
    let segment = world
        .segments
        .iter()
        .filter(|s| s.road == t.road && s.forward() == t.forward && s.kind != SegmentKind::Sector)
        .min_by(|a, b| {
            let along = |m: f64| if t.forward { m } else { road.length_m() - m };
            along(a.start_m).total_cmp(&along(b.start_m))
        })
        .map(|s| (s.name.clone(), s.kind));
    let heading = world.arriving_heading(arriving);
    let (ahead, left) = ((heading.cos(), heading.sin()), (-heading.sin(), heading.cos()));
    let samples = world.samples(t);
    let (o, mut walked, mut shape) = (samples[0], 0.0, vec![]);
    for (i, s) in samples.iter().enumerate() {
        if i > 0 {
            walked += (s.x - samples[i - 1].x).hypot(s.y - samples[i - 1].y);
        }
        let (dx, dy) = (s.x - o.x, s.y - o.y);
        shape.push([-(dx * left.0 + dy * left.1), dx * ahead.0 + dy * ahead.1]);
        if walked >= CARD_SHAPE_M {
            break;
        }
    }
    let towards = world.junction(world.end(t)).map(|j| j.name.clone());
    Branch { traversal: t, turn, angle, road: road.name.clone(), towards, segment, shape }
}

/// A gate's card: named for it, towards the junction past the far gate, with the road riding on there drawn straight
/// ahead from the arch and its climb or sprint.
fn through_gate(world: &WorldMap, t: Traversal, turn: Turn, angle: f64, name: &str) -> Branch {
    let on = world.next(t, Turn::Straight);
    let mut card = branch(world, t, on, turn, angle);
    card.traversal = t;
    card.road = name.to_string();
    card
}
