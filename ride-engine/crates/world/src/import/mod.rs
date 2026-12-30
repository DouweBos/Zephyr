//! A GPX file or a route drawn in the route builder, built into an island of its own from OpenFreeMap's vector
//! tiles and the Terrarium terrain tiles (ZephyrKit `World/Import/`). Downloads go through a caller's `Transport`.

pub mod builder;
pub mod builder_file;
pub mod climb_names;
pub mod drawn_route;
pub mod geo;
pub mod gpx;
pub mod map_features;
pub mod road_graph;
pub mod router;
pub mod source;
pub mod spurs;
pub mod terrain;
pub mod vector_tile;
pub mod xml;
