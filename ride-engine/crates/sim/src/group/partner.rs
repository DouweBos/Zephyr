//! An event's group ride leader waiting for you, and rejoining after a crash
//! (ZephyrKit `Ride/GroupRide+Partner.swift`, `GroupRide+Rejoin.swift`).

use super::GroupRide;

pub const CATCH_UP_GAP_S: f64 = 5.0;
pub const CATCH_UP_SHARE: f64 = 0.85;
pub const LONGEST_PARTNER_WAIT_S: f64 = 45.0;

impl GroupRide {
    /// Once a second: whether the partner should ease up to bring you back.
    pub(crate) fn watch_for_you(&mut self) {
        let Some(status) = self.partner_status() else { return self.stop_waiting(false) };
        if status.is_with() {
            return self.stop_waiting(false);
        }
        if !(status.gap_seconds > CATCH_UP_GAP_S && !self.partner_rode_on) {
            return;
        }
        let since = self.partner_waited_since.unwrap_or(self.time);
        if self.time - since >= LONGEST_PARTNER_WAIT_S {
            return self.stop_waiting(true);
        }
        self.partner_waited_since = Some(since);
        self.partner_waits = true;
    }

    pub(crate) fn stop_waiting(&mut self, rode_on: bool) {
        self.partner_waits = false;
        self.partner_waited_since = None;
        self.partner_rode_on = rode_on;
    }

    /// Back on the road after the app closed mid-ride: the riders come up round you where you left off.
    pub fn rejoin(&mut self, distance: f64, time: f64) {
        let shift = distance - self.riders[0].distance;
        for r in &mut self.riders {
            r.distance += shift;
        }
        if let Some(roll) = &mut self.roll_out {
            roll.anchor_m += shift;
        }
        self.time = time;
        if let Some(run) = &mut self.run {
            run.fence_since = None;
        }
    }
}
