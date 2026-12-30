//! A group ride's fence: too far off the front of the leader for too long and you leave the event
//! (ZephyrKit `Ride/GroupRide+Fence.swift`; convention: JOIN Ride's group-ride fence).

use super::GroupRide;
use crate::events::EventKind;
use serde::{Deserialize, Serialize};

pub const FENCE_M: f64 = 50.0;
pub const FENCE_COUNTDOWN_S: f64 = 30.0;
pub const FENCE_LAST_S: f64 = 10.0;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FenceStatus {
    pub ahead_seconds: f64,
    pub past_fence_m: f64,
    pub seconds_left: i64,
}

impl FenceStatus {
    pub fn is_last_seconds(&self) -> bool {
        self.seconds_left <= FENCE_LAST_S as i64
    }
}

impl GroupRide {
    fn watches_fence(&self) -> bool {
        let Some(run) = &self.run else { return false };
        run.kind == EventKind::GroupRide && run.left_at.is_none() && !run.finish_times.contains_key(&0) && self.pace_partner().is_some()
    }

    fn past_fence_m(&self) -> f64 {
        self.pace_partner().map(|l| self.you().distance - l.distance - FENCE_M).unwrap_or(0.0)
    }

    /// Once a second in a group ride: past the fence the countdown runs, behind it it clears, run out you leave.
    pub(crate) fn watch_the_fence(&mut self) {
        if !self.watches_fence() {
            return;
        }
        if !(self.past_fence_m() > 0.0) {
            if let Some(run) = &mut self.run {
                run.fence_since = None;
            }
            return;
        }
        let time = self.time;
        let run = self.run.as_mut().unwrap();
        let since = run.fence_since.unwrap_or(time);
        run.fence_since = Some(since);
        if time - since >= FENCE_COUNTDOWN_S {
            self.leave_event();
        }
    }

    /// You're out of the event: the group rides on without you and you ride on as a free ride.
    pub fn leave_event(&mut self) {
        let time = self.time;
        let Some(run) = &mut self.run else { return };
        if run.left_at.is_some() {
            return;
        }
        run.left_at = Some(time);
        run.fence_since = None;
        run.tow_until = None;
        self.stop_waiting(false);
    }

    /// The fence's countdown card, while you're past it.
    pub fn fence_status(&self) -> Option<FenceStatus> {
        if !self.watches_fence() {
            return None;
        }
        let since = self.run.as_ref()?.fence_since?;
        let leader = self.pace_partner()?;
        let left = (FENCE_COUNTDOWN_S - (self.time - since)).max(0.0);
        Some(FenceStatus {
            ahead_seconds: (self.you().distance - leader.distance) / self.you().speed.max(4.0),
            past_fence_m: self.past_fence_m().max(0.0),
            seconds_left: left.ceil() as i64,
        })
    }

    pub fn left_event_at(&self) -> Option<f64> {
        self.run.as_ref().and_then(|r| r.left_at)
    }
}
