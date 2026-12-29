//! Who rides in a group and their places in it (ZephyrKit `Ride/GroupRide+Roster.swift`).

use super::steering::{ROW_M, band, pair_row, place};
use super::{GroupRide, GroupRider, Role, YOUR_LANE, sort_by_less};
use crate::partner::PacePartner;
use crate::rng::SeededRandom;
use crate::route::Route;

pub(crate) const NAMES: [&str; 24] = [
    "Mara Kessel", "Joost Verhagen", "Lena Ostrow", "Tomas Reyes", "Ines Duarte", "Pieter Hals", "Noor Basri", "Felix Arnaud",
    "Sanne Mol", "Ruben Oakes", "Ada Lindqvist", "Milo Ferrante", "Yara Haddad", "Kenji Morita", "Elif Kaya", "Bram de Wit",
    "Clara Voss", "Dario Conti", "Freya Holm", "Oskar Brandt", "Lucía Prado", "Wim Ketel", "Hana Novak", "Theo Marsh",
];
/// The most bots a ride carries: the worlds draw this many.
pub const MAX_BOTS: usize = 15;
const GROUP_SIZE: (i64, i64) = (4, 9);
const JOINER_COUNT: (i64, i64) = (1, 3);
const SOLO_COUNT: (i64, i64) = (2, 3);
/// Group riders' FTPs as shares of yours, so a group exists at any level.
pub(crate) const STRENGTH_SPREAD: [f64; 8] = [0.85, 0.9, 0.95, 1.0, 1.04, 1.09, 1.15, 1.24];
pub(crate) const WATTS_PER_KG_RANGE: (f64, f64) = (1.3, 6.2);
/// Riding with a pace partner the places beside and behind them are kept clear: their wheel is yours.
pub(crate) const PARTNER_PLACES: [i64; 2] = [-1, -2];
const RANK_ORDER: [i64; 15] = [1, -1, 2, -2, 3, -3, 4, -4, 5, -5, 6, -6, 7, -7, 8];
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

/// The bots a seed gives round a rider (or round a pace partner).
pub(crate) fn roster(seed: u64, your_kg: f64, your_ftp: f64, at: f64, is_loop: bool, partner: Option<&PacePartner>) -> Vec<GroupRider> {
    let mut random = SeededRandom::new(seed);
    let mut names: Vec<&str> = NAMES.to_vec();
    random.shuffle(&mut names);
    let mut names = std::collections::VecDeque::from(names);
    let group_count = random.int_closed(GROUP_SIZE.0, GROUP_SIZE.1) as usize;
    let joiners = random.int_closed(JOINER_COUNT.0, JOINER_COUNT.1) as usize;
    let solos = random.int_closed(SOLO_COUNT.0, SOLO_COUNT.1) as usize;
    // With a pace partner the group rides at their pace, so it's drawn strong enough to hold it.
    let centre = partner.map(|p| (p.watts_per_kg / 0.72).max(your_ftp / your_kg)).unwrap_or(your_ftp / your_kg);
    let mut spread = STRENGTH_SPREAD.to_vec();
    random.shuffle(&mut spread);
    let mut bots: Vec<GroupRider> = vec![];

    for k in 0..(group_count + joiners) {
        let name = names.pop_front().unwrap();
        let kg = random.double_closed(56.0, 88.0);
        let share = spread[k % spread.len()] * random.double_closed(0.97, 1.03);
        let wkg = clamp_wkg(centre * share);
        let pace = random.double_closed(0.55, 0.75);
        let reaction = random.double_closed(0.4, 1.2);
        let phase = random.double_closed(0.0, 2.0 * std::f64::consts::PI);
        let id = bots.len() as i64 + 1;
        let mut bot = GroupRider::new(id, name, kg, (wkg * kg).round(), at, YOUR_LANE, Role::Group, pace, 0, reaction, phase, None);
        if k >= group_count {
            bot.is_on_road = false;
            bot.joins_after = Some(random.double_closed(90.0, 900.0));
        } else if random.double_closed(0.0, 1.0) < 0.25 {
            bot.leaves_after = Some(random.double_closed(400.0, 1800.0));
        }
        bots.push(bot);
    }
    if let Some(partner) = partner {
        let ftp = partner.watts_per_kg * PacePartner::KG / 0.72;
        let id = bots.len() as i64 + 1;
        let mut bot = GroupRider::new(
            id,
            &partner.name,
            PacePartner::KG,
            ftp.round(),
            at + ROW_M,
            YOUR_LANE,
            Role::PacePartner,
            0.72,
            0,
            0.8,
            1.3,
            Some(partner.watts_per_kg),
        );
        bot.partner_pace = Some(partner.pace);
        bots.push(bot);
    }
    for k in 0..solos {
        let name = names.pop_front().unwrap();
        let kg = random.double_closed(56.0, 88.0);
        // Riders ahead go slower, so you catch them; riders behind faster. An open road's solo riders are all ahead.
        let ahead = !is_loop || k % 2 == 0;
        let gap = random.double_closed(250.0, 1100.0);
        let wkg = clamp_wkg(centre * random.double_closed(0.85, 1.2));
        let pace = if ahead { random.double_closed(0.45, 0.58) } else { random.double_closed(0.8, 0.9) };
        let phase = random.double_closed(0.0, 2.0 * std::f64::consts::PI);
        let id = bots.len() as i64 + 1;
        let distance = at + if ahead { gap } else { -gap };
        bots.push(GroupRider::new(id, name, kg, (wkg * kg).round(), distance, YOUR_LANE - 0.3, Role::Solo, pace, 0, 1.0, phase, None));
    }
    // The strongest ride at the front; the weaker sit in at the back.
    let mut group: Vec<usize> = (0..bots.len()).filter(|&i| bots[i].role == Role::Group && bots[i].is_on_road).collect();
    sort_by_less(&mut group, |&a, &b| bots[a].ftp > bots[b].ftp);
    let places = places(group.len(), partner.is_some());
    for (k, &index) in group.iter().enumerate() {
        bots[index].rank = places[k];
        bots[index].distance = at + places[k] as f64 * ROW_M;
    }
    bots.truncate(MAX_BOTS);
    bots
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
                    if pair_row(ra.rank) > pair_row(rb.rank) && ra.distance < rb.distance - SWAP_M {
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
            if !group.contains(&b) {
                continue;
            }
            let (x, y) = (self.riders[a].rank, self.riders[b].rank);
            self.riders[a].rank = y;
            self.riders[b].rank = x;
            self.riders[a].blocked_s = 0.0;
        }
        // Two riders side by side on each other's side of the road swap places rather than block each other.
        let anchor = self.riders[self.anchor_index()].distance;
        let lane = |riders: &[GroupRider], k: usize, rank: i64| place(rank, band(route, riders[k].distance, 0.0), anchor, 1.0).1;
        for &a in &group {
            for &b in &group {
                if !(a < b && (self.riders[a].distance - self.riders[b].distance).abs() < super::steering::ALONGSIDE_M) {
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

    /// The next formation place nobody holds, for a rider joining the group.
    pub(crate) fn free_rank(&self) -> i64 {
        let held: Vec<i64> = self.riders.iter().filter(|r| r.role == Role::Group && r.is_on_road).map(|r| r.rank).collect();
        let led = self.partner_index.is_some();
        RANK_ORDER
            .iter()
            .copied()
            .filter(|&r| !led || r < 0)
            .find(|r| !held.contains(r) && !(led && PARTNER_PLACES.contains(r)))
            .unwrap_or(-9)
    }
}
