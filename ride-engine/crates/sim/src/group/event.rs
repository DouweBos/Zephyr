//! An event ridden as a group ride: its field, pen, line and drawn riders (ZephyrKit `Ride/GroupRide+Event.swift`).

use super::roster::{NAMES, MAX_BOTS, STRENGTH_SPREAD, clamp_wkg, places};
use super::steering::ROW_M;
use super::{GroupRide, GroupRider, Role, YOUR_LANE, first_max_by, sort_by_less};
use crate::events::load::{estimate, race_intensity};
use crate::events::{EventKind, RaceCategory, RideEvent};
use crate::rng::SeededRandom;
use crate::route::Route;
use crate::surface::SegmentKind;
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};

pub const ROLL_OUT_M: f64 = 1000.0;
pub const ROLL_OUT_SPEED: f64 = 30.0 / 3.6;
pub const ROLL_OUT_SHARE: f64 = 0.8;
pub const PEN_ROW_M: f64 = 2.0;
pub const PEN_SPACING_M: f64 = 0.9;
const PEN_COLUMNS: i64 = 3;
const OWN_CATEGORY_SHARE: f64 = 0.7;
const DRAWN_KEEP_M: f64 = 250.0;

pub(crate) const FIELD_NAMES: [&str; 24] = [
    "Aino Virta", "Bastien Leroy", "Cato Vermeer", "Dafne Rossi", "Emre Aslan", "Femke Bos", "Gael Moreau", "Hilde Strand",
    "Ivo Petrov", "Jana Dvorak", "Koen Smit", "Liv Berg", "Mateo Silva", "Nina Graf", "Olaf Nyberg", "Paz Romero",
    "Quinn Doyle", "Rosa Lind", "Sven Aalto", "Tess Kramer", "Uma Patel", "Viggo Dahl", "Wanda Kurz", "Xavi Soler",
];

/// An event ridden as a group ride: who's in it, where it ends, and what's been won so far.
#[derive(Debug, Clone, PartialEq)]
pub struct EventRun {
    pub kind: EventKind,
    pub name: String,
    /// Route metres where the gun goes, where the neutral roll-out ends, and the line.
    pub start_m: f64,
    pub roll_out_m: f64,
    pub finish_m: f64,
    pub(crate) field_wkg: f64,
    pub(crate) pace_scale: f64,
    pub is_summit_finish: bool,
    pub finish_times: BTreeMap<i64, f64>,
    pub finish_order: Vec<i64>,
    pub sprint_points: BTreeMap<i64, i64>,
    pub kom_points: BTreeMap<i64, i64>,
    pub(crate) crossings: BTreeMap<String, Vec<i64>>,
    /// The lines won so far, newest last, for the banners.
    pub lines: Vec<LineResult>,
    pub(crate) last: BTreeMap<i64, f64>,
    pub(crate) surge_until: f64,
    pub(crate) next_surge_at: f64,
    pub(crate) fence_since: Option<f64>,
    pub left_at: Option<f64>,
    pub(crate) tow_until: Option<f64>,
    pub(crate) bottle_ready_at: f64,
    pub(crate) bottles: i64,
    pub(crate) your_start_m: f64,
    pub rivals: BTreeSet<i64>,
}

impl EventRun {
    pub fn is_race(&self) -> bool {
        self.kind == EventKind::Race
    }

    pub fn distance_m(&self) -> f64 {
        self.finish_m - self.start_m
    }

    /// The field's median FTP per kilo, which the race's pace is set from.
    pub fn field_wkg(&self) -> f64 {
        self.field_wkg
    }

    pub fn pace_scale(&self) -> f64 {
        self.pace_scale
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Scorer {
    pub name: String,
    pub points: i64,
    pub is_you: bool,
}

/// One sprint or KOM line crossed: its name, the lap, and the points given so far.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LineResult {
    pub key: String,
    pub name: String,
    pub kind: SegmentKind,
    pub lap: i64,
    pub top: Vec<Scorer>,
}

/// The pen's columns and your row (0 the front) for `count` riders.
fn pen_shape(count: i64) -> (i64, i64) {
    (PEN_COLUMNS, (count + PEN_COLUMNS) / PEN_COLUMNS / 2)
}

/// How far the line is ahead of you in a pen of `count` riders.
pub fn pen_ahead_m(count: i64) -> f64 {
    (pen_shape(count.max(4)).1 + 1) as f64 * PEN_ROW_M
}

/// The pen's spots front to back for `count` riders round you at `distance`.
pub(crate) fn pen(count: i64, distance: f64) -> Vec<(f64, f64)> {
    let (columns, your_row) = pen_shape(count);
    let rows = (count + columns) / columns;
    let mut spots = vec![];
    for row in 0..(rows + 1) {
        for column in 0..columns {
            if row == your_row && column == 0 {
                continue;
            }
            spots.push((distance + (your_row - row) as f64 * PEN_ROW_M, YOUR_LANE - column as f64 * PEN_SPACING_M));
        }
    }
    spots.truncate(count as usize);
    spots
}

impl GroupRide {
    /// A ride that is `event` on `route`: its field of bots round your FTP and category, on the road at `at`. A group
    /// workout passes its template's `(indoor minutes, intensity factor)` for the pace's scale.
    pub fn for_event(
        event: &RideEvent,
        route: &Route,
        workout: Option<(i64, f64)>,
        your_kg: f64,
        your_ftp: f64,
        at: f64,
        seed: u64,
    ) -> Self {
        let mut ride = Self::new(seed, your_kg, your_ftp, at, route.is_loop, None);
        let mut random = SeededRandom::new(seed ^ 0xE7E4_7A11);
        let mut names: Vec<&str> = NAMES.iter().chain(FIELD_NAMES.iter()).copied().collect();
        random.shuffle(&mut names);
        let mut names = std::collections::VecDeque::from(names);
        let yours = RaceCategory::of(your_ftp, your_kg);
        let your_wkg = your_ftp / your_kg.max(1.0);
        let mut bots: Vec<GroupRider> = vec![];
        let count = 4.max(event.field_size);
        for k in 0..count {
            let kg = random.double_closed(56.0, 88.0);
            let roll = random.double_closed(0.0, 1.0);
            let spread = STRENGTH_SPREAD[k as usize % STRENGTH_SPREAD.len()];
            let mut wkg = match event.kind {
                EventKind::Race => {
                    let category = if roll < OWN_CATEGORY_SHARE {
                        yours
                    } else if roll < (1.0 + OWN_CATEGORY_SHARE) / 2.0 {
                        yours.above().unwrap_or(yours)
                    } else {
                        yours.below().unwrap_or(yours)
                    };
                    let (lo, hi) = category.range();
                    if category == yours {
                        hi.min(lo.max(your_wkg * random.double_closed(0.88, 1.14)))
                    } else {
                        random.double_closed(lo, hi)
                    }
                }
                EventKind::GroupRide => {
                    let leader = event.leader_watts_per_kg().unwrap_or(2.0);
                    (leader / 0.72).max(your_wkg) * spread * random.double_closed(0.97, 1.03)
                }
                EventKind::GroupWorkout => your_wkg * spread * random.double_closed(0.97, 1.03),
            };
            wkg = clamp_wkg(wkg);
            let name = names.pop_front().map(str::to_string).unwrap_or_else(|| format!("Rider {}", k + 1));
            let pace = if event.kind == EventKind::Race {
                random.double_closed(0.85, 0.92)
            } else {
                random.double_closed(0.6, 0.75)
            };
            let reaction = random.double_closed(0.4, 1.2);
            let phase = random.double_closed(0.0, 2.0 * std::f64::consts::PI);
            let mut bot = GroupRider::new(k + 1, &name, kg, (wkg * kg).round(), at, YOUR_LANE, Role::Group, pace, 0, reaction, phase, None);
            bot.category = Some(RaceCategory::of(bot.ftp, kg));
            bots.push(bot);
        }
        let mut wkgs: Vec<f64> = bots.iter().map(|b| b.ftp / b.kg).collect();
        sort_by_less(&mut wkgs, |a, b| a < b);
        let median = if wkgs.is_empty() { your_wkg } else { wkgs[wkgs.len() / 2] };
        // Races and group rides ride round a rider at the front holding the pace.
        if event.kind != EventKind::GroupWorkout && !bots.is_empty() {
            let lead = first_max_by(0..bots.len(), |&a, &b| bots[a].ftp / bots[a].kg < bots[b].ftp / bots[b].kg).unwrap_or(0);
            bots[lead].role = Role::PacePartner;
            bots[lead].hold_watts_per_kg =
                Some(if event.kind == EventKind::Race { median * ROLL_OUT_SHARE } else { event.leader_watts_per_kg().unwrap_or(2.0) });
            bots[lead].hold_speed = (event.kind == EventKind::Race).then_some(ROLL_OUT_SPEED);
            bots[lead].distance = at + ROW_M;
        }
        let led = bots.iter().any(|b| b.role == Role::PacePartner);
        let mut group: Vec<usize> = (0..bots.len()).filter(|&i| bots[i].role == Role::Group).collect();
        sort_by_less(&mut group, |&a, &b| bots[a].ftp > bots[b].ftp);
        let places = places(group.len(), led);
        for (k, &index) in group.iter().enumerate() {
            bots[index].rank = places[k];
            bots[index].distance = at + places[k] as f64 * ROW_M;
        }
        if event.kind == EventKind::Race {
            if let Some(lead) = bots.iter().position(|b| b.role == Role::PacePartner) {
                let spots = pen(bots.len() as i64, at);
                let order = std::iter::once(lead).chain(group.iter().copied());
                for (spot, index) in spots.into_iter().zip(order) {
                    bots[index].distance = spot.0;
                    bots[index].lane = spot.1;
                }
            }
        }
        if !ride.is_loop {
            if let Some(rearmost) = bots.iter().map(|b| b.distance).reduce(f64::min) {
                if rearmost < 0.0 {
                    for b in &mut bots {
                        b.distance -= rearmost;
                    }
                }
            }
        }
        ride.riders[0].category = Some(yours);
        ride.riders.truncate(1);
        ride.riders.extend(bots);
        ride.partner_index = ride.riders.iter().position(|r| r.role == Role::PacePartner);
        ride.rides_your_workout = event.kind == EventKind::GroupWorkout;
        // A race's line is at the pen's front, ahead of you; other events start where you are.
        let field = ride.riders.len() as i64 - 1;
        let line = at + if event.kind == EventKind::Race { pen_ahead_m(field) } else { 0.0 };
        let distance = event.distance_m(route);
        let mut run = EventRun {
            kind: event.kind,
            name: event.name.clone(),
            start_m: line,
            roll_out_m: line + ROLL_OUT_M.min(distance * 0.1),
            finish_m: line + distance,
            field_wkg: median,
            pace_scale: 1.0,
            is_summit_finish: event.is_summit_finish(),
            finish_times: BTreeMap::new(),
            finish_order: vec![],
            sprint_points: BTreeMap::new(),
            kom_points: BTreeMap::new(),
            crossings: BTreeMap::new(),
            lines: vec![],
            last: BTreeMap::new(),
            surge_until: 0.0,
            next_surge_at: 150.0,
            fence_since: None,
            left_at: None,
            tow_until: None,
            bottle_ready_at: 0.0,
            bottles: 0,
            your_start_m: at,
            rivals: BTreeSet::new(),
        };
        // The pace is tuned on a half-hour race; longer ones are ridden easier, as their load curve says.
        if let Some(load) = estimate(event, route, workout, median * 75.0, 75.0) {
            run.pace_scale = race_intensity(load.minutes as f64) / race_intensity(30.0);
        }
        ride.run = Some(run);
        ride.drawn_slots = (1..=MAX_BOTS.min(ride.riders.len() - 1)).collect();
        ride
    }

    /// The riders the worlds draw, at most `MAX_BOTS`, each keeping their slot until far from you or the rider watched.
    pub fn drawn(&self) -> Vec<&GroupRider> {
        if self.riders.len() - 1 <= MAX_BOTS {
            return self.bots().iter().collect();
        }
        self.drawn_slots.iter().map(|&k| &self.riders[k]).collect()
    }

    pub(crate) fn redraw_slots(&mut self) {
        if self.riders.len() - 1 <= MAX_BOTS {
            return;
        }
        let focus = self.focus_id.and_then(|id| self.riders.iter().position(|r| r.id == id));
        let here = focus.map(|k| self.riders[k].distance).unwrap_or(self.you().distance);
        let mut waiting: Vec<usize> =
            (1..self.riders.len()).filter(|i| !self.drawn_slots.contains(i) && self.riders[*i].is_on_road).collect();
        sort_by_less(&mut waiting, |&a, &b| {
            (self.riders[a].distance - here).abs() < (self.riders[b].distance - here).abs()
        });
        let mut waiting = std::collections::VecDeque::from(waiting);
        for slot in 0..self.drawn_slots.len() {
            let gap = (self.riders[self.drawn_slots[slot]].distance - here).abs();
            if gap <= DRAWN_KEEP_M {
                continue;
            }
            let Some(&next) = waiting.front() else { continue };
            if !((self.riders[next].distance - here).abs() < gap) {
                continue;
            }
            self.drawn_slots[slot] = next;
            waiting.pop_front();
        }
        // The rider watched is always drawn, in place of whoever's furthest from them.
        if let Some(focus) = focus {
            if !self.drawn_slots.contains(&focus) {
                let far = first_max_by(0..self.drawn_slots.len(), |&a, &b| {
                    (self.riders[self.drawn_slots[a]].distance - here).abs() < (self.riders[self.drawn_slots[b]].distance - here).abs()
                });
                if let Some(far) = far {
                    self.drawn_slots[far] = focus;
                }
            }
        }
    }

    /// The camera follows `id` (None or 0: you again); the riders drawn gather round them at once.
    pub fn focus(&mut self, id: Option<i64>) {
        self.focus_id = if id == Some(0) { None } else { id };
        self.redraw_slots();
    }

    /// Once a second in an event: lines and the finish, the pace at the front, and the race's moves.
    pub(crate) fn run_event(&mut self, route: &Route) {
        let Some(mut run) = self.run.take() else { return };
        self.redraw_slots();
        self.score_lines(&mut run, route);
        if let Some(k) = self.partner_index {
            if run.is_race() && !self.riders[k].sits_up {
                let (wkg, speed) = self.race_pace(&mut run, self.riders[k].distance);
                self.riders[k].hold_watts_per_kg = Some(wkg);
                self.riders[k].hold_speed = speed;
            }
        }
        if run.is_race() {
            self.race_moves(&run, route);
        }
        for r in &self.riders {
            run.last.insert(r.id, r.distance);
        }
        self.run = Some(run);
    }
}
