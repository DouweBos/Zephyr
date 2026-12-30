//! Zephyr Ride's simulation, trainer logic and workout player, ported from ZephyrKit (`Ride/`, `Events/`, `Trainer/`)
//! and held at parity with it by golden files the Swift tests write (`ride-engine/tests/golden/sim/`). No platform
//! dependencies: time comes in as arguments, Bluetooth bytes go in and out as slices.

pub mod rng;
pub mod route;
pub mod surface;
pub mod trainer;
pub mod workout;
pub mod fit;
pub mod drafting;
pub mod events;
pub mod group;
pub mod partner;
pub mod physics;
pub mod race_watch;
pub mod ride;
pub mod segments;
pub mod world_riders;
