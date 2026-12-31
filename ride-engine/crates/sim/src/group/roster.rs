//! The places riders hold in a group and how they swap them (ZephyrKit `Ride/GroupRide+Roster.swift`).

use super::steering::{band, pair_row, place};
use super::{GroupRide, GroupRider, Role};
use crate::route::Route;

pub(crate) const NAMES: [&str; 24] = [
    "Mara Kessel", "Joost Verhagen", "Lena Ostrow", "Tomas Reyes", "Ines Duarte", "Pieter Hals", "Noor Basri", "Felix Arnaud",
    "Sanne Mol", "Ruben Oakes", "Ada Lindqvist", "Milo Ferrante", "Yara Haddad", "Kenji Morita", "Elif Kaya", "Bram de Wit",
    "Clara Voss", "Dario Conti", "Freya Holm", "Oskar Brandt", "Lucía Prado", "Wim Ketel", "Hana Novak", "Theo Marsh",
];
/// The most bots a ride carries: the worlds draw this many.
pub const MAX_BOTS: usize = 15;
/// Group riders' FTPs as shares of yours, so a group exists at any level.
pub(crate) const STRENGTH_SPREAD: [f64; 8] = [0.85, 0.9, 0.95, 1.0, 1.04, 1.09, 1.15, 1.24];
pub(crate) const WATTS_PER_KG_RANGE: (f64, f64) = (1.3, 6.2);
/// Riding with a pace partner the places beside and behind them are kept clear: their wheel is yours.
pub(crate) const PARTNER_PLACES: [i64; 2] = [-1, -2];
const SWAP_M: f64 = 1.5;
const STUCK_S: f64 = 2.0;

pub(crate) fn clamp_wkg(wkg: f64) -> f64 {
    WATTS_PER_KG_RANGE.1.min(WATTS_PER_KG_RANGE.0.max(wkg))
}

/// Formation places for `count` riders: half ahead of you without a leader, all behind a pace partner but their wheel.
pub(crate) fn places(count: usize, led: bool) -> Vec<i64> {
    let front = if led { 0 } else { (count as i64 + 1) / 2 };
    let mut out: Vec<i64> = (0..front).map(|k| front - k).collect();
    out.extend((1..=count as i64 + 2).map(|k| -k).filter(|r| !led || !PARTNER_PLACES.contains(r)));
    out
}

impl GroupRide {
    /// Once a second: places follow the road, and riders out of order or boxed in swap places.
    pub(crate) fn re_rank(&mut self, route: &Route) {
        let group: Vec<usize> = (0..self.riders.len())
            .filter(|&i| {
                let r = &self.riders[i];
                r.role == Role::Group && r.is_on_road && !r.is_away() && self.in_touch(r, &self.riders)
            })
            .collect();
        for _ in 0..3 {
            for &a in &group {
                for &b in &group {
                    let (ra, rb) = (&self.riders[a], &self.riders[b]);
                    if ra.leader != rb.leader {
                        continue;
                    }
                    let row = |r: &GroupRider| pair_row(self.rank_round_you(r, r.rank, band(route, r.distance, 0.0)));
                    if row(ra) > row(rb) && ra.distance < rb.distance - SWAP_M {
                        let (x, y) = (ra.rank, rb.rank);
                        self.riders[a].rank = y;
                        self.riders[b].rank = x;
                    }
                }
            }
        }
        // Held up behind someone of the group for a couple of seconds, they take each other's places.
        for &a in &group {
            if self.riders[a].blocked_s < STUCK_S {
                continue;
            }
            let by = self.riders[a].blocked_by;
            let Some(b) = self.riders.iter().position(|r| Some(r.id) == by) else { continue };
            if !group.contains(&b) || self.riders[a].leader != self.riders[b].leader {
                continue;
            }
            let (x, y) = (self.riders[a].rank, self.riders[b].rank);
            self.riders[a].rank = y;
            self.riders[b].rank = x;
            self.riders[a].blocked_s = 0.0;
        }
        // Two riders side by side on each other's side of the road swap places rather than block each other.
        let fallback = self.anchor_index();
        let lane = |riders: &[GroupRider], k: usize, rank: i64| {
            let anchor = super::anchor_in(fallback, &riders[k], riders).distance;
            place(rank, band(route, riders[k].distance, 0.0), anchor, 1.0).1
        };
        for &a in &group {
            for &b in &group {
                if !(a < b && self.riders[a].leader == self.riders[b].leader && (self.riders[a].distance - self.riders[b].distance).abs() < super::steering::ALONGSIDE_M) {
                    continue;
                }
                let (ra, rb) = (self.riders[a].rank, self.riders[b].rank);
                let r = &self.riders;
                let now = (r[a].lane - lane(r, a, ra)).abs() + (r[b].lane - lane(r, b, rb)).abs();
                let swapped = (r[a].lane - lane(r, a, rb)).abs() + (r[b].lane - lane(r, b, ra)).abs();
                if swapped < now - 0.3 {
                    self.riders[a].rank = rb;
                    self.riders[b].rank = ra;
                }
            }
        }
    }
}
