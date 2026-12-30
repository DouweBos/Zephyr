//! A ride's road: a point every 10 m with its height and heading, plus the surfaces, segments and junctions along it
//! (ZephyrKit `Ride/Route.swift`). The world crate owns the type and builds it from the island's roads; the sim reads it.

pub use world::road::RoadSample;
pub use world::route::{CLIMB_GRADE, Climb, Route, RoutePoint, RoutePosition, RouteStyle};
pub use world::rider_pose::RiderPose;
