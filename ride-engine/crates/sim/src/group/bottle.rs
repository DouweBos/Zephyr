//! The sticky bottle, a game assist for group rides (ZephyrKit `Ride/GroupRide+Bottle.swift`; convention: JOIN Ride's
//! sticky bottle). It moves you, never your power: the trainer, ERG and the ride's load never hear it.

use super::{CONTACT_M, GroupRide, GroupRider, Role, first_min_by};
use crate::events::EventKind;
use serde::{Deserialize, Serialize};

pub const BOTTLE_FROM_M: f64 = 20.0;
pub const TOW_S: f64 = 30.0;
pub const TOW_CLOSE_MAX: f64 = 4.0;
pub const TOW_DONE_M: f64 = 3.0;
pub const BOTTLE_COOLDOWN_S: f64 = 180.0;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CatchUpStatus {
    pub metres_to_group: f64,
    pub ready_in_seconds: i64,
    pub is_towing: bool,
}

impl CatchUpStatus {
    pub fn is_ready(&self) -> bool {
        self.ready_in_seconds == 0 && !self.is_towing
    }
}

impl GroupRide {
    /// The group's last rider still with its leader and ahead of you: who a dropped rider chases.
    fn group_tail(&self) -> Option<&GroupRider> {
        let leader = self.pace_partner()?;
        let you = self.you().distance;
        first_min_by(
            self.riders.iter().filter(|r| {
                (r.role == Role::Group || r.is_pace_partner())
                    && r.is_on_road
                    && !r.sits_up
                    && !r.is_away()
                    && leader.distance - r.distance < CONTACT_M
                    && r.distance > you
            }),
            |a, b| a.distance < b.distance,
        )
    }

    fn offers_bottle(&self) -> bool {
        let Some(run) = &self.run else { return false };
        run.kind == EventKind::GroupRide && run.left_at.is_none() && !run.finish_times.contains_key(&0)
    }

    /// "Too far behind" and the bottle, while you're off the back of a group ride or on the bottle.
    pub fn catch_up_status(&self) -> Option<CatchUpStatus> {
        if !self.offers_bottle() {
            return None;
        }
        let run = self.run.as_ref()?;
        let tail = self.group_tail()?;
        let gap = tail.distance - self.you().distance;
        let towing = run.tow_until.is_some_and(|u| self.time < u);
        if !(towing || gap > BOTTLE_FROM_M) {
            return None;
        }
        Some(CatchUpStatus {
            metres_to_group: gap,
            ready_in_seconds: (run.bottle_ready_at - self.time).max(0.0).ceil() as i64,
            is_towing: towing,
        })
    }

    /// Takes the sticky bottle when it's offered and ready; returns whether it was taken.
    pub fn take_bottle(&mut self) -> bool {
        if self.catch_up_status().map(|s| s.is_ready()) != Some(true) {
            return false;
        }
        let time = self.time;
        let run = self.run.as_mut().unwrap();
        run.tow_until = Some(time + TOW_S);
        run.bottle_ready_at = time + BOTTLE_COOLDOWN_S;
        run.bottles += 1;
        true
    }

    /// Once a second: the tow lets go on the group's wheel or when its time is up.
    pub(crate) fn watch_the_tow(&mut self) {
        let Some(until) = self.run.as_ref().and_then(|r| r.tow_until) else { return };
        let gap = self.group_tail().map(|t| t.distance - self.you().distance).unwrap_or(0.0);
        if self.time >= until || gap <= TOW_DONE_M || !self.offers_bottle() {
            self.run.as_mut().unwrap().tow_until = None;
        }
    }

    /// Your speed with the bottle's pull; only your place on the road changes.
    pub fn towed(&self, speed: f64) -> f64 {
        let Some(until) = self.run.as_ref().and_then(|r| r.tow_until) else { return speed };
        if !(self.time < until) {
            return speed;
        }
        let Some(tail) = self.group_tail() else { return speed };
        let gap = tail.distance - self.you().distance;
        if !(gap > TOW_DONE_M) {
            return speed;
        }
        speed.max(tail.speed + TOW_CLOSE_MAX.min((gap - TOW_DONE_M) * 0.25))
    }

    pub fn bottles_taken(&self) -> i64 {
        self.run.as_ref().map(|r| r.bottles).unwrap_or(0)
    }
}
