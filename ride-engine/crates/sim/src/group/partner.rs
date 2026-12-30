//! The pace partner waiting for you, changing partners mid-ride, and rejoining after a crash
//! (ZephyrKit `Ride/GroupRide+Partner.swift`, `GroupRide+Rejoin.swift`).

use super::roster::{MAX_BOTS, PARTNER_PLACES};
use super::steering::ROW_M;
use super::{GroupRide, GroupRider, Role, YOUR_LANE, sort_by_less};
use crate::partner::PacePartner;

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

    /// A new pace partner mid-ride, alongside you on the wheel ahead; the group re-forms behind them.
    pub fn change_partner(&mut self, partner: &PacePartner) {
        let ftp = (partner.watts_per_kg * PacePartner::KG / 0.72).round();
        let had_partner = self.partner_index.is_some();
        let slot = self.partner_index.unwrap_or_else(|| {
            if self.riders.len() <= MAX_BOTS {
                self.riders.len()
            } else {
                self.riders.iter().rposition(|r| r.role == Role::Solo).unwrap_or(self.riders.len() - 1)
            }
        });
        let you = self.you().clone();
        let mut rider = GroupRider::new(
            slot as i64,
            &partner.name,
            PacePartner::KG,
            ftp,
            you.distance + ROW_M,
            YOUR_LANE,
            Role::PacePartner,
            0.72,
            0,
            0.8,
            1.3,
            Some(partner.watts_per_kg),
        );
        rider.partner_pace = Some(partner.pace);
        rider.speed = you.speed;
        rider.heard_speed = you.speed;
        rider.power = partner.watts_per_kg * PacePartner::KG;
        if slot < self.riders.len() {
            self.riders[slot] = rider;
        } else {
            self.riders.push(rider);
        }
        self.partner_index = Some(slot);
        self.stop_waiting(false);
        if had_partner {
            return;
        }
        // The partner leads: the group drops in behind them, strongest first, leaving their wheel to you.
        let mut group: Vec<usize> =
            (0..self.riders.len()).filter(|&i| self.riders[i].role == Role::Group && self.riders[i].is_on_road).collect();
        sort_by_less(&mut group, |&a, &b| self.riders[a].ftp > self.riders[b].ftp);
        let places: Vec<i64> = (1..=group.len() as i64 + 2).map(|k| -k).filter(|r| !PARTNER_PLACES.contains(r)).collect();
        for (k, &index) in group.iter().enumerate() {
            self.riders[index].rank = places[k];
        }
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
        self.next_move_at = self.next_move_at.max(time + 90.0);
        self.breakaway_at = self.breakaway_at.max(time + 240.0);
        if let Some(run) = &mut self.run {
            run.fence_since = None;
        }
    }
}
