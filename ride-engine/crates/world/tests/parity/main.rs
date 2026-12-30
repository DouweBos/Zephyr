//! Parity with ZephyrKit's world: every test compares against goldens written by Swift's `WorldGoldenTests`.
//! The port follows Swift's float operations in order, so every quantity must match bit for bit (tolerance 0).
mod common;
mod features;
mod import;
mod land;
mod roads;
mod rides;
mod routes;
