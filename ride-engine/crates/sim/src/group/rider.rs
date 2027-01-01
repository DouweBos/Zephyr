//! One rider of a group ride (ZephyrKit `Ride/GroupRider.swift`): you (id 0) or a bot with their own weight, FTP and habits.

use crate::drafting::PackSpot;
use crate::events::RaceCategory;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Role {
    You,
    Group,
    Solo,
    PacePartner,
}

/// What a group rider is up to beyond riding in the group, each until a time on the ride's clock.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub enum Move {
    #[default]
    None,
    Attack(f64),
    Sprint(f64),
    Breakaway(f64),
    Spent(f64),
}

#[derive(Debug, Clone, PartialEq)]
pub struct GroupRider {
    pub id: i64,
    pub name: String,
    pub kg: f64,
    pub ftp: f64,
    pub role: Role,
    pub is_on_road: bool,
    pub mv: Move,
    /// Metres along the route, laps included.
    pub distance: f64,
    /// Metres right of a main road's centre line.
    pub lane: f64,
    pub speed: f64,
    pub power: f64,
    pub draft: f64,
    /// Joules left above FTP (W′).
    pub reserve: f64,
    pub hold_watts_per_kg: Option<f64>,
    /// A speed held instead, with `hold_watts_per_kg` its ceiling: a race's neutral roll-out.
    pub hold_speed: Option<f64>,
    /// The rider they follow: a pacer or a world rider they've joined.
    pub leader: Option<i64>,
    /// Two letters, for a world rider.
    pub country: Option<String>,
    pub pace: f64,
    pub rank: i64,
    pub reaction: f64,
    pub phase: f64,
    pub heard_speed: f64,
    pub is_blocked: bool,
    pub blocked_by: Option<i64>,
    pub blocked_s: f64,
    pub passing_id: Option<i64>,
    pub passing_lane: f64,
    pub lane_speed: f64,
    pub sits_up: bool,
    pub category: Option<RaceCategory>,
}

impl GroupRider {
    #[allow(clippy::too_many_arguments)]
    pub fn new(
        id: i64,
        name: &str,
        kg: f64,
        ftp: f64,
        distance: f64,
        lane: f64,
        role: Role,
        pace: f64,
        rank: i64,
        reaction: f64,
        phase: f64,
        hold_watts_per_kg: Option<f64>,
    ) -> Self {
        Self {
            id,
            name: name.into(),
            kg,
            ftp,
            role,
            is_on_road: true,
            mv: Move::None,
            distance,
            lane,
            speed: 0.0,
            power: 0.0,
            draft: 0.0,
            reserve: super::RESERVE_J,
            hold_watts_per_kg,
            hold_speed: None,
            leader: None,
            country: None,
            pace,
            rank,
            reaction,
            phase,
            heard_speed: 0.0,
            is_blocked: false,
            blocked_by: None,
            blocked_s: 0.0,
            passing_id: None,
            passing_lane: 0.0,
            lane_speed: 0.0,
            sits_up: false,
            category: None,
        }
    }

    pub fn is_you(&self) -> bool {
        self.id == 0
    }

    pub fn is_leaving(&self) -> bool {
        self.sits_up
    }

    pub fn is_pace_partner(&self) -> bool {
        self.role == Role::PacePartner
    }

    pub fn watts_per_kg(&self) -> f64 {
        self.power / self.kg
    }

    pub fn cadence(&self) -> f64 {
        legs(self.power, self.ftp, self.speed)
    }

    pub fn spot(&self) -> PackSpot {
        PackSpot { distance: self.distance, lane: self.lane }
    }

    /// Away on an attack, a sprint or a breakaway.
    pub fn is_away(&self) -> bool {
        matches!(self.mv, Move::Attack(_) | Move::Sprint(_) | Move::Breakaway(_))
    }
}

/// A row of the rider list: who, how hard, and seconds ahead of you (positive) or behind.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GroupStanding {
    pub id: i64,
    pub name: String,
    #[serde(default)]
    pub country: Option<String>,
    pub watts_per_kg: f64,
    pub gap_seconds: f64,
    pub is_you: bool,
    pub is_pace_partner: bool,
    pub is_rival: bool,
}

/// Metres a road bike rolls per crank turn in its lowest gear: 34×32 on a 2.105 m wheel.
const LOWEST_GEAR_M: f64 = 2.105 * 34.0 / 32.0;

/// A rider's rpm: coasting below 15 W, spinning faster the harder they ride, but never faster than the lowest gear
/// turns at their speed, so a slow climber grinds rather than spinning in place.
pub fn legs(power: f64, ftp: f64, speed: f64) -> f64 {
    if power < 15.0 || ftp <= 0.0 {
        return 0.0;
    }
    let spin = 104f64.min(70f64.max(84.0 + 22.0 * (power / ftp - 0.7)));
    spin.min(speed.max(0.0) / LOWEST_GEAR_M * 60.0)
}

#[cfg(test)]
mod tests {
    use super::legs;

    #[test]
    fn a_slow_climber_grinds_in_the_lowest_gear_rather_than_spinning_in_place() {
        // 2.1 W/kg up 9%: about 7 km/h, where 34×32 turns at some 54 rpm, not the 87 the effort alone would spin.
        let rpm = legs(153.0, 196.0, 2.0);
        assert!((50.0..58.0).contains(&rpm), "{rpm}");
        assert!((legs(153.0, 196.0, 9.0) - 85.0).abs() < 2.0, "on the flat the effort sets it");
        assert_eq!(legs(10.0, 196.0, 9.0), 0.0, "coasting");
    }
}
