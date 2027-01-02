//! What a road is made of and where the timed segments are, as a route carries them (ZephyrKit `World/RoadSurface.swift`,
//! `World/Segments.swift`). Shared with the world crate, which lays them out.

pub use world::road::{ROAD_HALF_WIDTH, Traversal};
pub use world::segments::{ClimbKilometre, RouteSegment, Segment, SegmentKind};
pub use world::surface::{RoadSurface, SurfaceStretch, Tyres, TRACK_DOUBLE, TRACK_NARROW};
