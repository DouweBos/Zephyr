//! Zephyr Ride's calendar (ZephyrKit `Events/EventSchedule.swift`): something every half hour from 06:00 to 23:30, a
//! group ride, a race and a group workout in turn. The same day always gives the same calendar. The world supplies the
//! routes and the catalog the group workouts; the caller gives the day's local midnight.

use super::{EventKind, Finish, RideEvent};
use crate::physics::RidePhysics;
use crate::rng::SeededRandom;
use crate::route::Route;

pub const FIRST_HOUR: i64 = 6;
pub const SLOT_MINUTES: i64 = 30;
pub const SLOTS: i64 = 36;
const KINDS: [EventKind; 3] = [EventKind::GroupRide, EventKind::Race, EventKind::GroupWorkout];

struct Series {
    name: &'static str,
    routes: &'static [&'static str],
    minutes: i64,
    band: Option<(f64, f64)>,
    finish: Option<Finish>,
}

const fn race(name: &'static str, routes: &'static [&'static str], minutes: i64) -> Series {
    Series { name, routes, minutes, band: None, finish: None }
}

const fn ride(name: &'static str, routes: &'static [&'static str], minutes: i64, band: (f64, f64)) -> Series {
    Series { name, routes, minutes, band: Some(band), finish: None }
}

const RACES: [Series; 9] = [
    race("Harbour Crit City", &["harbour-crit"], 30),
    race("Polder Points Race", &["polder-loop", "windmill-run", "polder-ring"], 40),
    race("Cobbler's Classic", &["polder-classic", "three-walls"], 50),
    race("Hill Masters", &["beacon-loop", "chapel-circuit", "ridgeway"], 45),
    race("Coast Road Race", &["harbour-loop", "lighthouse-loop", "north-coast"], 60),
    race("Col du Vent Challenge", &["col-du-vent", "high-passes"], 75),
    // Two laps of Newland Polder's flat loops, the Westgate Sprint's points every lap.
    race("Westgate Points Race", &["outer-dyke", "newland-ring"], 75),
    // Once round the Isle Circuit, the line at the top of Isle Hill.
    Series { name: "Isle Hill Classic", routes: &["isle-circuit"], minutes: 0, band: None, finish: Some(Finish::Summit) },
    // Heuvelland's walls: the classic once, or laps of the Bergrade Loop, the line at Mergelrode atop the Bergrade Wall.
    race("Heuvelland Classic", &["heuvelland-classic", "bergrade-loop"], 80),
];
const SUMMIT_RACE: Series = Series {
    name: "Summit Showdown",
    routes: &["alpe-dhuez", "ventoux-bedoin", "stelvio-prato", "koppenberg", "col-du-vent", "the-long-road"],
    minutes: 0,
    band: None,
    finish: Some(Finish::Summit),
};
const SUMMIT_HOURS: [i64; 2] = [11, 20];
const LONG_RACE: Series = race("Tour of Aeolia", &["island-tour", "tour-of-aeolia", "grand-tour"], 120);
const GROUP_RIDES: [Series; 5] = [
    ride("Social Spin", &["polder-ring", "dyke-and-saltpans", "harbour-loop", "newland-ring"], 45, (1.5, 2.0)),
    ride("Endurance Club", &["two-bays", "mills-and-marsh", "valley-circuit", "isle-circuit", "old-isle"], 75, (2.0, 2.5)),
    ride("Coastal Coffee Ride", &["cliffs-and-vines", "lighthouse-loop", "north-coast", "tern-isle"], 60, (1.8, 2.3)),
    ride("Tempo Train", &["windmill-run", "polder-loop", "saltpans-and-sluices", "outer-dyke"], 50, (2.8, 3.3)),
    ride("Climbers' Club", &["beech-hills", "pinewood-gravel", "ventoux-bedoin", "alpe-dhuez", "gull-head"], 70, (2.3, 2.8)),
];
/// The weekend's long ride at 09:00 on Saturday and Sunday: once round the Grand Tour at endurance pace.
const WEEKEND_RIDE: Series = ride("Grand Tour Weekender", &["grand-tour"], 180, (2.0, 2.5));
const WEEKEND_RIDE_HOUR: i64 = 9;
/// Group workouts ride flat loops, so the field stays together while ERG sets everyone's resistance.
pub const WORKOUT_ROUTES: [&str; 7] =
    ["polder-ring", "polder-loop", "windmill-run", "mills-and-marsh", "dyke-and-saltpans", "newland-ring", "outer-dyke"];
/// The categories group workouts turn through (`WorkoutCategory` raw values).
pub const WORKOUT_CATEGORIES: [&str; 6] = ["endurance", "sweetSpot", "threshold", "vo2max", "tempo", "recovery"];
const REFERENCE_WATTS: f64 = 225.0;

fn field_sizes(kind: EventKind) -> (i64, i64) {
    match kind {
        EventKind::GroupRide => (15, 40),
        EventKind::Race => (18, 40),
        EventKind::GroupWorkout => (12, 35),
    }
}

/// A catalog workout as the schedule picks it: in the library's order within its category.
#[derive(Debug, Clone, PartialEq)]
pub struct ScheduleWorkout {
    pub id: String,
    pub name: String,
    pub category: String,
    pub indoor_minutes: i64,
}

/// What the calendar needs from outside: the routes by id and the catalog's workouts.
pub trait ScheduleSource {
    fn route(&self, id: &str) -> Option<&Route>;
    fn workouts(&self, category: &str) -> Vec<ScheduleWorkout>;
    fn workout(&self, id: &str) -> Option<ScheduleWorkout>;
}

/// Whole laps of `route_id` closest to `minutes` at a steady `watts`, at least one.
pub fn laps(source: &dyn ScheduleSource, route_id: &str, minutes: i64, watts: f64, kg: f64) -> i64 {
    let Some(route) = source.route(route_id) else { return 1 };
    let lap = RidePhysics::new(kg).estimated_seconds(route, watts);
    1.max((minutes as f64 * 60.0 / lap.max(1.0)).round() as i64)
}

/// Every event of the day whose local midnight is `midnight` (seconds since 2001-01-01 UTC), labelled `day`
/// (`YYYY-MM-DD`), in start order.
pub fn lay_out(source: &dyn ScheduleSource, midnight: f64, day: &str) -> Vec<RideEvent> {
    let days = (midnight / 86400.0) as i64;
    let mut random = SeededRandom::new((days as u64).wrapping_mul(0x9E37_79B9_7F4A_7C15) ^ 0xE7E5);
    let mut events = vec![];
    let mut workout_turn = days % WORKOUT_CATEGORIES.len() as i64;
    let weekend = is_weekend(day);
    for slot in 0..SLOTS {
        let minute = FIRST_HOUR * 60 + slot * SLOT_MINUTES;
        let start = midnight + minute as f64 * 60.0;
        let kind = KINDS[(slot % 3) as usize];
        let id = format!("{day}-{:02}{:02}", FIRST_HOUR + slot / 2, (slot % 2) * 30);
        let (lo, hi) = field_sizes(kind);
        let field = random.int_closed(lo, hi);
        let event = |kind, name: &str, route: &str, laps, band, workout_id, finish| RideEvent {
            id: id.clone(),
            kind,
            name: name.into(),
            start,
            route_id: route.into(),
            laps,
            band,
            workout_id,
            field_size: field,
            session_id: None,
            finish,
        };
        match kind {
            EventKind::Race => {
                let series = if minute == 12 * 60 + 30 {
                    &LONG_RACE
                } else if SUMMIT_HOURS.iter().any(|h| h * 60 == minute) {
                    &SUMMIT_RACE
                } else {
                    &RACES[random.int_half_open(0, RACES.len() as i64) as usize]
                };
                let route = series.routes[random.int_half_open(0, series.routes.len() as i64) as usize];
                let laps = if series.finish == Some(Finish::Summit) {
                    1
                } else {
                    laps(source, route, series.minutes, REFERENCE_WATTS * 1.05, 75.0)
                };
                events.push(event(EventKind::Race, series.name, route, laps, None, None, series.finish));
            }
            EventKind::GroupRide => {
                let series = if weekend && minute == WEEKEND_RIDE_HOUR * 60 {
                    &WEEKEND_RIDE
                } else {
                    &GROUP_RIDES[random.int_half_open(0, GROUP_RIDES.len() as i64) as usize]
                };
                let route = series.routes[random.int_half_open(0, series.routes.len() as i64) as usize];
                let mid = series.band.map(|(a, b)| (a + b) / 2.0).unwrap_or(2.0);
                let laps = laps(source, route, series.minutes, mid * crate::partner::KG, crate::partner::KG);
                events.push(event(EventKind::GroupRide, series.name, route, laps, series.band, None, None));
            }
            EventKind::GroupWorkout => {
                let category = WORKOUT_CATEGORIES[(workout_turn % WORKOUT_CATEGORIES.len() as i64) as usize];
                workout_turn += 1;
                let pick: Vec<ScheduleWorkout> =
                    source.workouts(category).into_iter().filter(|w| (40..=75).contains(&w.indoor_minutes)).collect();
                if pick.is_empty() {
                    continue;
                }
                let template = &pick[random.int_half_open(0, pick.len() as i64) as usize];
                let route = WORKOUT_ROUTES[random.int_half_open(0, WORKOUT_ROUTES.len() as i64) as usize];
                let laps = laps(source, route, template.indoor_minutes, REFERENCE_WATTS * 0.75, 75.0);
                events.push(event(EventKind::GroupWorkout, &template.name, route, laps, None, Some(template.id.clone()), None));
            }
        }
    }
    events
}

/// Whether `day` (`YYYY-MM-DD`, the calendar's own date) is a Saturday or Sunday.
fn is_weekend(day: &str) -> bool {
    let p: Vec<i64> = day.split('-').filter_map(|v| v.parse().ok()).collect();
    let [y, m, d] = p[..] else { return false };
    // Days since 1970-01-01 (a Thursday), Howard Hinnant's civil-from-days inverse.
    let y = if m <= 2 { y - 1 } else { y };
    let era = y.div_euclid(400);
    let yoe = y - era * 400;
    let doy = (153 * (if m > 2 { m - 3 } else { m + 9 }) + 2) / 5 + d - 1;
    let days = era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468;
    // 0 is Thursday: Saturday is 2, Sunday 3.
    matches!(days.rem_euclid(7), 2 | 3)
}

/// The group workouts of the planned session's category ride the session itself; when its category isn't on the
/// rotation, those nearest 12:30 and 18:30 do. Tests (`is_test`) never ride as group workouts. Hours are reckoned from
/// `midnight`, so a daylight-saving day reads an hour off Swift's calendar.
pub fn ride_planned(
    source: &dyn ScheduleSource,
    events: &mut [RideEvent],
    midnight: f64,
    session_id: &str,
    template: &ScheduleWorkout,
    is_test: bool,
) {
    if is_test {
        return;
    }
    let workouts: Vec<usize> = (0..events.len()).filter(|&i| events[i].kind == EventKind::GroupWorkout).collect();
    let mut chosen: Vec<usize> = workouts
        .iter()
        .copied()
        .filter(|&i| {
            events[i].workout_id.as_deref().and_then(|id| source.workout(id)).is_some_and(|w| w.category == template.category)
        })
        .collect();
    if chosen.is_empty() {
        let hour = |i: usize| (events[i].start - midnight) / 3600.0;
        chosen = [12.5, 18.5]
            .iter()
            .filter_map(|&h| {
                workouts.iter().copied().fold(None, |best: Option<usize>, i| match best {
                    Some(b) if !((hour(i) - h).abs() < (hour(b) - h).abs()) => Some(b),
                    _ => Some(i),
                })
            })
            .collect();
    }
    for index in chosen {
        let laps = laps(source, &events[index].route_id, template.indoor_minutes, REFERENCE_WATTS * 0.75, 75.0);
        let e = &mut events[index];
        e.name = template.name.clone();
        e.laps = laps;
        e.workout_id = Some(template.id.clone());
        e.session_id = Some(session_id.into());
    }
}
