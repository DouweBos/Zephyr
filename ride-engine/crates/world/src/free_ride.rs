//! A free ride: an open road that grows at each junction the way the rider chose to turn, and where one stopped so
//! the next carries on from there (ZephyrKit's former `FreeRide` and `FreeRideSpot`).

use crate::road::{Junction, Traversal};
use crate::route::{Route, RouteStyle};
use crate::world_map::{Turn, WorldMap};

pub const ROUTE_ID: &str = "free-ride";
/// Roads are added this far before the rider reaches the end of the known road.
pub const LOOKAHEAD_M: f64 = 400.0;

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
        let Some(&last) = self.traversals.last() else { return false };
        if self.route.length_m() - distance_m >= LOOKAHEAD_M {
            return false;
        }
        self.traversals.push(world.next(last, self.turn));
        self.turn = Turn::Straight;
        self.route = road(world, &self.traversals);
        true
    }

    /// Where on the island the rider is, `distance_m` into this free ride.
    pub fn spot(&self, distance_m: f64) -> Spot {
        let passed = self.route.junctions_m.iter().filter(|&&j| j <= distance_m).count();
        let index = passed.min(self.traversals.len() - 1);
        let along = distance_m - if index == 0 { 0.0 } else { self.route.junctions_m[index - 1] };
        Spot::new(self.traversals[index], along)
    }

    /// The road the next turn would take, its first 60 samples, for the minimap to show.
    pub fn turn_road(&self, world: &WorldMap) -> Vec<crate::road::RoadSample> {
        let Some(&last) = self.traversals.last() else { return vec![] };
        world.samples(world.next(last, self.turn)).into_iter().take(60).collect()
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

    /// Market Square, heading up Market Lane along the brook towards the Downs: where free rides start by default.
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
