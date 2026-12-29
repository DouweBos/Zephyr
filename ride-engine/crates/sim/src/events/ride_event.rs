//! One event on Zephyr Ride's calendar and the race categories (ZephyrKit `Events/RideEvent.swift`). Dates are seconds
//! since 2001-01-01 UTC (Swift's reference date), as the schedule lays them out.

use crate::route::Route;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum EventKind {
    GroupRide,
    GroupWorkout,
    Race,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Finish {
    Line,
    Summit,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RideEvent {
    pub id: String,
    pub kind: EventKind,
    pub name: String,
    /// Seconds since 2001-01-01 UTC.
    pub start: f64,
    pub route_id: String,
    pub laps: i64,
    /// The group ride leader's W/kg band; they ride its middle.
    #[serde(default)]
    pub band: Option<(f64, f64)>,
    #[serde(default)]
    pub workout_id: Option<String>,
    /// Bots signed up, not counting you.
    pub field_size: i64,
    #[serde(default)]
    pub session_id: Option<String>,
    #[serde(default)]
    pub finish: Option<Finish>,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Availability {
    Upcoming(f64),
    Pen(f64),
    LateJoin(f64),
    Closed,
}

impl RideEvent {
    pub const PEN_OPENS_S: f64 = 600.0;
    pub const LATE_JOIN_S: f64 = 600.0;

    pub fn is_summit_finish(&self) -> bool {
        self.kind == EventKind::Race && self.finish == Some(Finish::Summit)
    }

    /// To the line on `route` (the event's route): every lap, or to the climb's top on the last lap of a summit finish.
    pub fn distance_m(&self, route: &Route) -> f64 {
        match (self.is_summit_finish(), route.summit_m()) {
            (true, Some(summit)) => route.length_m() * (self.laps - 1) as f64 + summit,
            _ => route.length_m() * self.laps as f64,
        }
    }

    /// The leader's pace: the band's middle, to a tenth.
    pub fn leader_watts_per_kg(&self) -> Option<f64> {
        self.band.map(|(lo, hi)| ((lo + hi) / 2.0 * 10.0).round() / 10.0)
    }

    pub fn availability(&self, now: f64) -> Availability {
        let to_start = self.start - now;
        if to_start > Self::PEN_OPENS_S {
            return Availability::Upcoming(to_start - Self::PEN_OPENS_S);
        }
        if to_start > 0.0 {
            return Availability::Pen(to_start);
        }
        if self.kind != EventKind::Race && -to_start < Self::LATE_JOIN_S {
            return Availability::LateJoin(-to_start);
        }
        Availability::Closed
    }

    pub fn can_join(&self, now: f64) -> bool {
        matches!(self.availability(now), Availability::Pen(_) | Availability::LateJoin(_))
    }
}

/// Race categories by FTP per kilo, as Zwift's category enforcement sets them.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, PartialOrd, Ord)]
pub enum RaceCategory {
    A,
    B,
    C,
    D,
}

impl RaceCategory {
    pub const ALL: [RaceCategory; 4] = [Self::A, Self::B, Self::C, Self::D];

    pub fn floor(self) -> (f64, f64) {
        match self {
            Self::A => (4.2, 250.0),
            Self::B => (3.36, 200.0),
            Self::C => (2.63, 150.0),
            Self::D => (0.0, 0.0),
        }
    }

    pub fn range(self) -> (f64, f64) {
        match self {
            Self::A => (4.2, 5.4),
            Self::B => (3.36, 4.2),
            Self::C => (2.63, 3.36),
            Self::D => (1.8, 2.63),
        }
    }

    pub fn of(ftp: f64, kg: f64) -> RaceCategory {
        let wkg = ftp / kg.max(1.0);
        [Self::A, Self::B, Self::C].into_iter().find(|c| wkg >= c.floor().0 && ftp >= c.floor().1).unwrap_or(Self::D)
    }

    pub fn above(self) -> Option<RaceCategory> {
        let i = self as usize;
        (i > 0).then(|| Self::ALL[i - 1])
    }

    pub fn below(self) -> Option<RaceCategory> {
        Self::ALL.get(self as usize + 1).copied()
    }

    pub fn letter(self) -> &'static str {
        ["A", "B", "C", "D"][self as usize]
    }
}
