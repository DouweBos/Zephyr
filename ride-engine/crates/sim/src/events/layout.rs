//! Where an event's arches and pen stand along its route (ZephyrKit `Events/EventCourseLayout.swift`).

use crate::group::{EventRun, PEN_ROW_M};
use crate::rng::remainder;
use crate::route::Route;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Arch {
    Start,
    Finish,
    StartFinish,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Gate {
    pub arch: Arch,
    pub metres: f64,
}

#[derive(Debug, Clone, PartialEq)]
pub struct EventCourseLayout {
    pub gates: Vec<Gate>,
    /// A race's pen, metres along the route behind the start.
    pub pen: Option<(f64, f64)>,
}

impl EventCourseLayout {
    pub const SHARED_ARCH_M: f64 = 25.0;
    pub const PEN_SLACK_M: f64 = 6.0;

    pub fn new(run: &EventRun, route: &Route, riders: i64) -> Self {
        let lap = route.length_m();
        let apart = if lap > 0.0 && route.is_loop {
            remainder(run.finish_m - run.start_m, lap).abs()
        } else {
            (run.finish_m - run.start_m).abs()
        };
        let gates = if apart < Self::SHARED_ARCH_M {
            vec![Gate { arch: Arch::StartFinish, metres: run.finish_m }]
        } else {
            vec![Gate { arch: Arch::Start, metres: run.start_m }, Gate { arch: Arch::Finish, metres: run.finish_m }]
        };
        let depth = (riders / 3 + 1) as f64 * PEN_ROW_M + Self::PEN_SLACK_M;
        Self { gates, pen: run.is_race().then(|| (run.start_m - depth, run.start_m)) }
    }
}
