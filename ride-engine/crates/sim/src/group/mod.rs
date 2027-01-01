//! A group ride (ZephyrKit `Ride/GroupRide*.swift`): you and a group drawn round your strength on the same road, each
//! moved by the power model with the drag their place saves them. The same seed always gives the same group.

mod bottle;
mod event;
mod fence;
mod inside;
mod moves;
mod partner;
mod race;
mod results;
mod rider;
pub(crate) use rider::legs;
mod rivals;
mod roster;
mod spacing;
mod start;
mod steering;
#[cfg(test)]
mod band_tests;

pub use bottle::CatchUpStatus;
pub use event::{EventRun, LineResult, PEN_ROW_M, Scorer, pen_ahead_m};
pub use fence::FenceStatus;
pub use results::{RaceGroup, RaceGroupLabel, RacePosition, Neighbour};
pub use rider::{GroupRider, GroupStanding, Move, Role};
pub use rivals::{RivalGap, RivalPick, RivalPicks};
pub use roster::MAX_BOTS;
pub use spacing::{FOOTPRINT_CLEAR_M, FOOTPRINT_LENGTH_M, FOOTPRINT_WIDTH_M, footprint_gap, lanes, lanes_ahead};
pub use start::{ROLL_OUT_MOVING, SETTLED_GAIN, open_start};
pub use steering::{LaneBand, ROW_M, band, place};

use crate::drafting::{self, PackSpot};
use crate::partner::PacePartnerStatus;
use crate::physics::RidePhysics;
use crate::route::Route;
use crate::events::EventKind;

/// Bots within this many metres of you ride with you; further off they ride their own pace.
pub const CONTACT_M: f64 = 150.0;
/// W′, the work above FTP a bot can spend before they're down to holding FTP.
pub const RESERVE_J: f64 = 18_000.0;
pub const SURGE_SHARE: f64 = 1.6;
pub const EMPTY_SHARE: f64 = 0.95;
pub const FLOOR_SHARE: f64 = 0.45;
pub const POWER_SETTLE_S: f64 = 0.7;
pub const LANE_RANGE: (f64, f64) = (1.2, 4.3);
pub const YOUR_LANE: f64 = 3.75;
pub const MAX_LANE_SPEED: f64 = 0.8;
pub const SHOULDER_M: f64 = 0.7;
pub const WHEEL_OVERLAP_M: f64 = 0.4;
pub const FOLLOW_M: f64 = 6.0;
pub const PLACE_SLACK_M: f64 = 0.5;
pub const LEAVING_SHARE: f64 = 0.4;
pub const COAST_GRADE: f64 = -0.03;
pub const DESCENT_SLACK_M: f64 = 8.0;

/// W′ comes back exponentially below FTP, faster the further below (Skiba 2012).
pub fn recovery_tau(below: f64) -> f64 {
    546.0 * (-0.01 * below.max(0.0)).exp() + 316.0
}

/// Whom `rider` holds their place round among `all`: their leader on the road, else the rider at `fallback`.
pub(crate) fn anchor_in<'a>(fallback: usize, rider: &GroupRider, all: &'a [GroupRider]) -> &'a GroupRider {
    rider.leader.and_then(|id| all.iter().find(|r| r.id == id && r.is_on_road)).unwrap_or(&all[fallback])
}

/// W′ balance after `dt` at `power`.
pub fn reserve(reserve: f64, power: f64, ftp: f64, dt: f64) -> f64 {
    if power > ftp {
        return (reserve - (power - ftp) * dt).max(0.0);
    }
    reserve + (RESERVE_J - reserve) * (1.0 - (-dt / recovery_tau(ftp - power)).exp())
}

/// Swift's `max(by:)`: the first of equal maxima (Rust's `max_by` keeps the last).
pub fn first_max_by<T>(items: impl IntoIterator<Item = T>, less: impl Fn(&T, &T) -> bool) -> Option<T> {
    let mut it = items.into_iter();
    let mut best = it.next()?;
    for e in it {
        if less(&best, &e) {
            best = e;
        }
    }
    Some(best)
}

/// Swift's `min(by:)`: the first of equal minima.
pub fn first_min_by<T>(items: impl IntoIterator<Item = T>, less: impl Fn(&T, &T) -> bool) -> Option<T> {
    let mut it = items.into_iter();
    let mut best = it.next()?;
    for e in it {
        if less(&e, &best) {
            best = e;
        }
    }
    Some(best)
}

/// Swift's stable `sorted(by:)` from a strict `<`.
pub fn sort_by_less<T>(items: &mut [T], less: impl Fn(&T, &T) -> bool) {
    items.sort_by(|a, b| {
        if less(a, b) {
            std::cmp::Ordering::Less
        } else if less(b, a) {
            std::cmp::Ordering::Greater
        } else {
            std::cmp::Ordering::Equal
        }
    });
}

#[derive(Debug, Clone, PartialEq)]
pub struct GroupRide {
    pub riders: Vec<GroupRider>,
    pub time: f64,
    pub(crate) is_loop: bool,
    pub(crate) seed: u64,
    pub(crate) partner_index: Option<usize>,
    pub partner_waits: bool,
    pub(crate) partner_waited_since: Option<f64>,
    pub(crate) partner_rode_on: bool,
    /// In a group workout the field rides your workout with you, matching your efforts without spending their reserve.
    pub rides_your_workout: bool,
    /// Outside an event: the riders are the world's, riding their own way.
    pub lobby: bool,
    /// The event this ride is, when it's one.
    pub run: Option<EventRun>,
    pub(crate) drawn_slots: Vec<usize>,
    pub focus_id: Option<i64>,
    pub(crate) roll_out: Option<start::RollOut>,
    /// The pacer whose group you ride inside, set by the ride: none riding alone or a workout.
    pub ride_in: Option<i64>,
    pub(crate) your_rank: Option<i64>,
}

impl GroupRide {
    /// You alone on the road; the riders round you come from the world (`world_riders`) or an event's field.
    pub fn alone(seed: u64, your_kg: f64, your_ftp: f64, at: f64, is_loop: bool) -> Self {
        let you = GroupRider::new(0, "You", your_kg, your_ftp, at, YOUR_LANE, Role::You, 0.65, 0, 1.0, 0.0, None);
        Self {
            riders: vec![you],
            time: 0.0,
            is_loop,
            seed,
            partner_index: None,
            partner_waits: false,
            partner_waited_since: None,
            partner_rode_on: false,
            rides_your_workout: false,
            lobby: false,
            run: None,
            drawn_slots: vec![],
            focus_id: None,
            roll_out: None,
            ride_in: None,
            your_rank: None,
        }
    }

    /// A world rider on your road joins the ride's riders.
    pub fn admit(&mut self, rider: GroupRider) {
        self.riders.push(rider);
    }

    /// A world rider leaves your road; the ride's other riders keep their places.
    pub fn dismiss(&mut self, id: i64) -> Option<GroupRider> {
        let k = self.riders.iter().position(|r| r.id == id && id != 0)?;
        Some(self.riders.remove(k))
    }

    pub fn rider(&self, id: i64) -> Option<&GroupRider> {
        self.riders.iter().find(|r| r.id == id)
    }

    pub fn rider_mut(&mut self, id: i64) -> Option<&mut GroupRider> {
        self.riders.iter_mut().find(|r| r.id == id)
    }

    pub fn you(&self) -> &GroupRider {
        &self.riders[0]
    }

    pub fn bots(&self) -> &[GroupRider] {
        &self.riders[1..]
    }

    pub fn pace_partner(&self) -> Option<&GroupRider> {
        self.partner_index.map(|k| &self.riders[k])
    }

    pub(crate) fn anchor_index(&self) -> usize {
        self.partner_index.unwrap_or(0)
    }

    /// Whom `rider` holds their place round: the rider they follow when they're on the road, else the ride's anchor.
    pub(crate) fn anchor_of<'a>(&self, rider: &GroupRider, all: &'a [GroupRider]) -> &'a GroupRider {
        anchor_in(self.anchor_index(), rider, all)
    }

    /// One step of `dt` seconds: you are where your own physics put you; the bots ride, everyone steers, and each
    /// rider's draft is worked out for the next step.
    pub fn step(&mut self, route: &Route, distance: f64, speed: f64, power: f64, dt: f64) {
        let was = self.time;
        self.time += dt;
        self.riders[0].distance = distance;
        self.riders[0].speed = speed;
        self.riders[0].power = power;
        let every_second = self.time as i64 != was as i64;
        if every_second {
            self.end_roll_out();
            self.re_rank(route);
            if self.run.as_ref().map(|r| r.kind) != Some(EventKind::Race) {
                self.watch_for_you();
            }
            self.watch_the_fence();
            self.watch_the_tow();
        }
        if every_second && self.run.is_some() {
            self.run_event(route);
        }
        for k in 1..self.riders.len() {
            if self.riders[k].is_on_road && !self.rolls_out(k) {
                self.ride(k, route, dt);
            }
        }
        self.roll_on(route, dt);
        self.place_you(route);
        let before = self.riders.clone();
        // A race's field holds its pen's lines while it rolls out, so the pen doesn't jostle itself apart.
        let race = self.run.as_ref().is_some_and(|r| r.is_race());
        for k in 0..self.riders.len() {
            if !(race && self.rolls_out(k)) {
                self.steer(k, &before, route, dt);
            }
        }
        self.keep_wheels_apart(route);
        let spots: Vec<PackSpot> = self.riders.iter().filter(|r| r.is_on_road).map(|r| r.spot()).collect();
        for k in 0..self.riders.len() {
            if self.riders[k].is_on_road {
                let own = self.riders[k].spot();
                self.riders[k].draft = drafting::saving(own, spots.iter().copied().filter(|s| *s != own));
            }
        }
    }

    fn ride(&mut self, k: usize, route: &Route, dt: f64) {
        let mut bot = self.riders[k].clone();
        let anchor = self.anchor_of(&bot, &self.riders).clone();
        let grade = route.smoothed_grade(bot.distance, 30.0);
        let physics = RidePhysics::new(bot.kg);
        // Riders push on uphill and ease off down, and their effort drifts over minutes.
        let effort = 1.0 + 0.35f64.min((-0.7f64).max(grade * 4.0));
        let t = self.time;
        let wave = 1.0 + 0.08 * (t * 0.021 + bot.phase).sin() + 0.04 * (t * 0.077 + bot.phase * 2.0).sin();
        let mut floor = if grade < COAST_GRADE { 0.0 } else { bot.ftp * FLOOR_SHARE * effort };
        let mut ceiling = if bot.reserve > 0.0 { bot.ftp * SURGE_SHARE } else { bot.ftp * EMPTY_SHARE };
        let leaving = bot.is_leaving();
        // Once a race's front rider is over the line, the rest race their own way to it.
        let in_touch = bot.role == Role::Group
            && !leaving
            && (anchor.distance - bot.distance).abs() < CONTACT_M
            && !(anchor.sits_up && self.run.is_some());
        let was = bot.distance;
        bot.heard_speed += (anchor.speed - bot.heard_speed) * (1.0 - (-dt / bot.reaction).exp());
        let mut want = bot.ftp * (if leaving { LEAVING_SHARE } else { bot.pace }) * effort * wave;
        let mut short_of_place = true;
        match bot.mv {
            Move::Attack(_) => want = bot.ftp * 1.4,
            Move::Sprint(_) => want = bot.ftp * SURGE_SHARE,
            Move::Breakaway(_) => want = bot.ftp * 0.98 * (1.0 + 0.03 * (t * 0.05 + bot.phase).sin()),
            Move::Spent(_) => ceiling = ceiling.min(bot.ftp * 0.85),
            Move::None => {}
        }
        if let Some(hold) = bot.hold_watts_per_kg {
            want = hold
                * bot.kg
                * crate::partner::shape(grade)
                * (1.0 + 0.02 * (t * 0.05 + bot.phase).sin())
                * (if self.partner_waits { partner::CATCH_UP_SHARE } else { 1.0 });
            // Rolling out short of a held speed (off the line), they ride up to it at their ceiling rather than creep up.
            if let Some(speed) = bot.hold_speed {
                want = if self.roll_out.is_some() && bot.speed < speed - 0.5 { hold * bot.kg } else { (hold * bot.kg).min(physics.steady_power(speed, grade, bot.draft)) };
            }
            floor = 0.0;
            ceiling = f64::INFINITY;
        } else if in_touch && !bot.is_away() {
            let (power, behind) = self.hold_place(&bot, &anchor, grade, route, &physics);
            want = power;
            short_of_place = behind > 1.0;
            // Holding a place, they can ease right off to drop back into it.
            floor = 0.0;
            if self.rides_your_workout {
                ceiling = ceiling.max(want);
            }
            // Sitting in down a descent: coast rather than soft-pedal, unless moving up past someone.
            if grade < COAST_GRADE && behind < DESCENT_SLACK_M && bot.passing_id.is_none() {
                want = 0.0;
            }
        }
        let target = ceiling.min(floor.max(want));
        bot.power += (target - bot.power) * (1.0 - (-dt / POWER_SETTLE_S).exp());
        if (self.rides_your_workout && in_touch) || bot.hold_watts_per_kg.is_some() {
            bot.reserve = RESERVE_J;
        } else {
            bot.reserve = reserve(bot.reserve, bot.power, bot.ftp, dt);
        }
        bot.speed = physics.advance(bot.speed, bot.power, grade, bot.draft, dt);
        bot.distance += bot.speed * dt;
        if !self.is_loop {
            bot.distance = bot.distance.min(route.length_m());
        }
        bot.is_blocked = false;
        // Nobody rides through the wheel in front; the pace partner's group gives way to them instead.
        let limit = drafting::BIKE_LENGTH_M + 0.2;
        for other in &self.riders {
            if !other.is_on_road || other.id == bot.id || (bot.is_pace_partner() && other.role == Role::Group) {
                continue;
            }
            let ahead = other.distance - bot.distance;
            if ahead > 0.0 && ahead < limit && other.distance - was >= limit && (other.lane - bot.lane).abs() < WHEEL_OVERLAP_M {
                bot.distance = other.distance - drafting::BIKE_LENGTH_M - 0.2;
                bot.is_blocked = true;
                bot.blocked_by = Some(other.id);
                bot.speed = bot.speed.min(other.speed);
            }
        }
        // Held on and off while waiting behind a wheel still counts as held; held at their own place is just following.
        bot.blocked_s = if bot.is_blocked && short_of_place { bot.blocked_s + dt } else { (bot.blocked_s - dt / 4.0).max(0.0) };
        self.riders[k] = bot;
    }

    /// The power to hold a formation place round the anchor, and how far short of it they are.
    fn hold_place(&self, bot: &GroupRider, anchor: &GroupRider, grade: f64, route: &Route, physics: &RidePhysics) -> (f64, f64) {
        let steep = 1f64.min(0f64.max(grade / 0.08));
        let band = steering::band(route, bot.distance, steering::LOOKAHEAD_MIN_M.max(bot.speed * steering::LOOKAHEAD_S));
        let drift = 0.4 * (self.time * 0.03 + bot.phase).sin();
        let place = self.place_round_you(bot, band, anchor.distance, 1.0 + 1.5 * steep).0 + drift;
        let error = place - bot.distance;
        let slack = if error > 0.0 { (error - PLACE_SLACK_M).max(0.0) } else { (error + PLACE_SLACK_M).min(0.0) };
        let mut goal = (bot.heard_speed + 1.5f64.min((-1.2f64).max(slack * 0.2))).max(0.0);
        let wheel = first_min_by(
            self.riders.iter().filter(|r| {
                r.is_on_road
                    && r.id != bot.id
                    && (r.lane - bot.lane).abs() < WHEEL_OVERLAP_M
                    && r.distance > bot.distance
                    && r.distance - bot.distance < FOLLOW_M
            }),
            |a, b| a.distance < b.distance,
        );
        // Held up, they wait for a gap rather than push into the wheel.
        if bot.is_blocked {
            goal = goal.min(bot.speed);
        }
        // Single file, someone alongside whose wheel is their place: ease back to drop in behind.
        if band.abreast() == 1 {
            if let Some(beside) = self.riders.iter().find(|r| {
                r.is_on_road
                    && r.id != bot.id
                    && (r.distance - bot.distance).abs() < steering::ALONGSIDE_M
                    && r.distance >= place
                    && (r.lane - bot.lane).abs() < 1.2
            }) {
                goal = goal.min((beside.speed - 0.5).max(0.0));
            }
        }
        if let Some(wheel) = wheel {
            let room = wheel.distance - bot.distance - (drafting::BIKE_LENGTH_M + 0.45);
            goal = goal.min((wheel.speed + room * 0.6).max(0.0));
        }
        // Gaining speed over about two seconds, never more than 0.6 m/s at a time, so nobody lunges.
        let accelerate = (physics.mass_kg() + 1.0) * 0.6f64.min((-0.6f64).max(goal - bot.speed)) / 2.0 * bot.speed.max(1.0);
        (physics.steady_power(goal, grade, bot.draft) + accelerate, error)
    }

    /// The riders on the road nearest you, front to back, with their gaps in seconds at your speed.
    pub fn standings(&self, limit: usize) -> Vec<GroupStanding> {
        let you = self.you();
        let pace = you.speed.max(4.0);
        let rivals = self.rival_ids();
        let mut nearest: Vec<&GroupRider> = self.riders.iter().filter(|r| r.is_on_road).collect();
        sort_by_less(&mut nearest, |a, b| (a.distance - you.distance).abs() < (b.distance - you.distance).abs());
        nearest.truncate(limit);
        sort_by_less(&mut nearest, |a, b| a.distance > b.distance);
        nearest
            .into_iter()
            .map(|r| GroupStanding {
                id: r.id,
                name: r.name.clone(),
                country: r.country.clone(),
                watts_per_kg: r.watts_per_kg(),
                gap_seconds: (r.distance - you.distance) / pace,
                is_you: r.is_you(),
                is_pace_partner: r.is_pace_partner(),
                is_rival: rivals.contains(&r.id),
            })
            .collect()
    }

    /// The pace partner's gap to you in seconds at your speed, for the HUD.
    pub fn partner_status(&self) -> Option<PacePartnerStatus> {
        if let Some(run) = &self.run {
            if run.kind == EventKind::Race || run.left_at.is_some() {
                return None;
            }
        }
        let partner = self.pace_partner()?;
        let hold = partner.hold_watts_per_kg?;
        Some(PacePartnerStatus {
            name: partner.name.clone(),
            watts_per_kg: hold,
            gap_seconds: (partner.distance - self.you().distance) / self.you().speed.max(4.0),
            is_waiting: self.partner_waits,
        })
    }
}
