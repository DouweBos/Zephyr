//! Aeolia's lobby: who's riding right now, the same for everyone who asks at the same moment, as if they were real
//! players. The backend serves it (`GET /api/world/lobby`, from `engine/src/world/lobby.ts`); offline the engine
//! works out the same lobby here from the clock alone, bit for bit (`tests/lobby_golden.rs` replays the backend's).

use std::collections::HashSet;

use serde::{Deserialize, Serialize};

use super::pacers::PACERS;
use super::people::{Habit, Person, likes, people};
use crate::rng::SeededRandom;

/// Someone riding now: who they are, their route, when they logged on and off, and whom they ride with.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LobbyRider {
    pub id: i64,
    pub name: String,
    pub country: String,
    pub kg: f64,
    pub watts_per_kg: f64,
    pub build: u8,
    pub kit: u8,
    pub habit: Habit,
    #[serde(rename = "routeID")]
    pub route_id: String,
    /// Unix seconds.
    pub on_at: i64,
    pub off_at: i64,
    /// Where on their route they logged on, as a share of its length.
    pub start_fraction: f64,
    /// A pacer's id for a pacer's group, a person's for a friend riding with them.
    pub leader: Option<i64>,
    /// Riding their route the other way round.
    #[serde(default)]
    pub reverse: bool,
}

impl LobbyRider {
    /// The id of the route they ride, the way round they ride it (`world_riders::route_ids`).
    pub fn route_key(&self) -> String {
        if self.reverse { format!("{}{}", self.route_id, world::route_library::REVERSE) } else { self.route_id.clone() }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Lobby {
    /// Unix seconds.
    pub at: i64,
    /// Everyone riding, pacers included (not you).
    pub riding: usize,
    pub riders: Vec<LobbyRider>,
}

/// The part of the island a route rides through.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Style {
    Flats,
    Coast,
    Hills,
    Alpine,
    Classic,
}

/// A route the world's riders ride, with what draws them to it: its style and length in whole kilometres.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Ridden {
    pub id: &'static str,
    pub style: Style,
    pub km: f64,
    /// Its share, in thousandths, of riders spread evenly over the island's roads: most for the routes whose roads
    /// no other route rides (the classic climbs, the far isles), least for the polder's shared ones.
    pub even: u32,
}

impl Ridden {
    /// A loop round the island, ridden either way; a classic climb is up and back already.
    pub fn reversible(&self) -> bool {
        self.style != Style::Classic
    }
}

const fn r(id: &'static str, style: Style, km: f64, even: u32) -> Ridden {
    Ridden { id, style, km, even }
}

/// Every one of Aeolia's routes, the classic climbs too, so whichever you ride someone else is riding it.
pub const RIDDEN: [Ridden; 40] = [
    r("polder-ring", Style::Flats, 14.0, 9),
    r("polder-loop", Style::Flats, 19.0, 9),
    r("windmill-run", Style::Flats, 28.0, 9),
    r("dyke-and-saltpans", Style::Flats, 25.0, 9),
    r("saltpans-and-sluices", Style::Flats, 25.0, 9),
    r("mills-and-marsh", Style::Flats, 39.0, 9),
    r("newland-ring", Style::Flats, 21.0, 32),
    r("outer-dyke", Style::Flats, 25.0, 26),
    r("harbour-crit", Style::Coast, 4.0, 9),
    r("harbour-loop", Style::Coast, 20.0, 17),
    r("cliffs-and-vines", Style::Coast, 18.0, 15),
    r("lighthouse-loop", Style::Coast, 32.0, 34),
    r("north-coast", Style::Coast, 24.0, 21),
    r("two-bays", Style::Coast, 52.0, 9),
    r("polder-classic", Style::Coast, 29.0, 34),
    r("tern-isle", Style::Coast, 36.0, 85),
    r("beech-hills", Style::Hills, 24.0, 34),
    r("ridgeway", Style::Hills, 21.0, 9),
    r("valley-circuit", Style::Hills, 36.0, 9),
    r("bergrade-loop", Style::Hills, 13.0, 60),
    r("heuvelland-classic", Style::Hills, 49.0, 70),
    r("pinewood-gravel", Style::Hills, 24.0, 15),
    r("beacon-loop", Style::Hills, 14.0, 20),
    r("chapel-circuit", Style::Hills, 20.0, 30),
    r("vineyard-lanes", Style::Hills, 21.0, 9),
    r("three-walls", Style::Hills, 41.0, 9),
    r("old-isle", Style::Hills, 32.0, 37),
    r("isle-circuit", Style::Hills, 53.0, 43),
    r("gull-head", Style::Hills, 21.0, 27),
    r("col-du-vent", Style::Alpine, 33.0, 12),
    r("high-passes", Style::Alpine, 27.0, 47),
    r("the-long-road", Style::Alpine, 27.0, 24),
    r("island-tour", Style::Alpine, 73.0, 45),
    r("grand-tour", Style::Hills, 84.0, 86),
    r("tour-of-aeolia", Style::Alpine, 94.0, 9),
    r("market-to-the-alpe", Style::Alpine, 34.0, 12),
    r("ventoux-bedoin", Style::Classic, 22.0, 72),
    r("alpe-dhuez", Style::Classic, 14.0, 54),
    r("stelvio-prato", Style::Classic, 26.0, 81),
    r("koppenberg", Style::Classic, 3.0, 22),
];

/// Rides start in 10-minute slots; the longest lasts 3 hours.
pub const SLOT_S: i64 = 600;
const LOOKBACK_SLOTS: i64 = 19;
/// How many ride besides the pacers' groups: fewest round 6:30, most round 18:30.
pub const OTHERS: (usize, usize) = (360, 480);
pub const FOLLOWERS: (usize, usize) = (8, 15);
const FOLLOWERS_MEAN: f64 = 11.5;
/// A free ride's mean length in slots: 90 minutes on average, times 0.7–1.2.
const RIDE_SLOTS: f64 = 8.55;
/// A group stint's mean length in slots: 20–120 minutes.
const STINT_SLOTS: f64 = 7.0;
/// Rides a slot starts for each rider `others_at` asks for: friends add riders, a second ride of someone's takes one.
const RATE_SCALE: f64 = 0.86;
/// One ride in this many is on the rider's favourite route; the rest go where the island is busy at that hour.
const FAVOURITE: u64 = 3;
/// How many ride spread evenly over the roads (`Ridden::even`) for each who rides where it's popular.
const FLOOR: f64 = 3.0;

const SESSIONS: u64 = 0x5e55_1015;
const GROUPS: u64 = 0x6a0c_e125;
const FILL: u64 = 0xf111_0000;
const FRIENDS: u64 = 0xf41e_4d50;
const C1: u64 = 0x9e37_79b9_7f4a_7c15;
const C2: u64 = 0xbf58_476d_1ce4_e5b9;
const C3: u64 = 0x94d0_49bb_1331_11eb;

fn seeded(base: u64, a: i64, b: i64, c: i64) -> SeededRandom {
    SeededRandom::new(base ^ (a as u64).wrapping_mul(C1) ^ (b as u64).wrapping_mul(C2) ^ (c as u64).wrapping_mul(C3))
}

/// The hour of day at unix second `t`.
pub fn hour_at(t: i64) -> f64 {
    (t as f64).rem_euclid(86_400.0) / 3600.0
}

/// How many others ride at `hour`, rising and falling evenly between 06:30 and 18:30.
pub fn others_at(hour: f64) -> usize {
    let d = (hour - 18.5).rem_euclid(24.0);
    let busy = 1.0 - d.min(24.0 - d) / 12.0;
    (OTHERS.0 as f64 + (OTHERS.1 - OTHERS.0) as f64 * busy).round() as usize
}

/// How much riders want `route` at `hour`: the flat and coastal roads most, the climbs least; short rides at lunch
/// and at night, longer ones in the morning and the evening.
pub fn popularity(route: &Ridden, hour: f64) -> f64 {
    let style = match route.style {
        Style::Flats | Style::Coast => 1.0,
        Style::Hills => 0.8,
        Style::Alpine => 0.55,
        Style::Classic => 0.4,
    };
    let liked_km = match hour {
        h if (6.0..11.0).contains(&h) => 35.0,
        h if (11.0..14.0).contains(&h) => 20.0,
        h if (14.0..21.0).contains(&h) => 30.0,
        _ => 20.0,
    };
    let off = (route.km - liked_km) / 20.0;
    style / (1.0 + off * off)
}

/// The route a ride of `person`'s at `hour` takes: their favourite, or where it's busy, likelier in the favourite's
/// part of the island.
fn route_for(person: &Person, hour: f64, random: &mut SeededRandom) -> &'static str {
    if random.next_below(FAVOURITE) == 0 {
        return person.route;
    }
    let near = RIDDEN.iter().find(|r| r.id == person.route).map(|r| r.style);
    // Popularity by length, so a long route is as busy along its road as a short one.
    let weight = |r: &Ridden| (r.km * popularity(r, hour) + FLOOR * r.even as f64) * if Some(r.style) == near { 1.5 } else { 1.0 };
    let total = RIDDEN.iter().fold(0.0, |t, r| t + weight(r));
    let mut roll = random.double_half_open(0.0, total);
    for r in &RIDDEN {
        roll -= weight(r);
        if roll < 0.0 {
            return r.id;
        }
    }
    RIDDEN[RIDDEN.len() - 1].id
}

/// Those who hold a pacer's pace easily: a little under it (they hang on) up to well over, never a hammer.
pub fn candidates(pacer_wkg: f64) -> Vec<&'static Person> {
    people()
        .iter()
        .filter(|p| p.watts_per_kg >= pacer_wkg * 0.85 && p.watts_per_kg <= pacer_wkg * 1.6 && p.habit != Habit::Hammer)
        .collect()
}

struct Stint {
    person: &'static Person,
    on_at: i64,
    off_at: i64,
}

/// A pacer's group: one or two riders join each slot, stay 20 minutes to two hours, and leave.
fn group_at(k: usize, at: i64, riding: &HashSet<i64>) -> Vec<Stint> {
    let pool = candidates(PACERS[k].watts_per_kg);
    let joins = FOLLOWERS_MEAN / STINT_SLOTS;
    let now = at.div_euclid(SLOT_S);
    let mut stints: Vec<Stint> = vec![];
    for s in now - LOOKBACK_SLOTS..=now {
        let mut random = seeded(GROUPS, k as i64 + 1, s, 0);
        let n = joins.floor() as i64 + i64::from(random.double_half_open(0.0, 1.0) < joins.fract());
        for _ in 0..n {
            let person = pool[random.next_below(pool.len() as u64) as usize];
            let on_at = s * SLOT_S + random.next_below(SLOT_S as u64) as i64;
            let off_at = on_at + random.int_closed(20, 120) * 60;
            if on_at <= at && at < off_at && !riding.contains(&person.id) {
                // A later stint of theirs is the one they're on.
                stints.retain(|x| x.person.id != person.id);
                stints.push(Stint { person, on_at, off_at });
            }
        }
    }
    stints.sort_by(|a, b| a.on_at.cmp(&b.on_at).then(a.person.id.cmp(&b.person.id)));
    stints.truncate(FOLLOWERS.1);
    if stints.len() < FOLLOWERS.0 {
        // A quiet hour's regulars, the same for the whole hour.
        let hour = at.div_euclid(3600);
        let mut rest: Vec<&Person> =
            pool.into_iter().filter(|p| !riding.contains(&p.id) && !stints.iter().any(|s| s.person.id == p.id)).collect();
        let mut random = seeded(FILL, k as i64 + 1, hour, 0);
        while stints.len() < FOLLOWERS.0 && !rest.is_empty() {
            let person = rest.remove(random.next_below(rest.len() as u64) as usize);
            stints.push(Stint { person, on_at: hour * 3600, off_at: hour * 3600 + 3600 });
        }
    }
    stints
}

fn rider(p: &Person, route_id: &str, reverse: bool, on_at: i64, off_at: i64, start_fraction: f64, leader: Option<i64>) -> LobbyRider {
    LobbyRider {
        id: p.id,
        name: p.name.clone(),
        country: p.country.into(),
        kg: p.kg,
        watts_per_kg: p.watts_per_kg,
        build: p.build,
        kit: p.kit,
        habit: p.habit,
        route_id: route_id.into(),
        on_at,
        off_at,
        start_fraction,
        leader,
        reverse,
    }
}

struct Ride {
    person: &'static Person,
    route: &'static str,
    reverse: bool,
    on_at: i64,
    off_at: i64,
    start: f64,
    friends: u64,
}

/// The rides slot `s` starts: as many as its hour wants, each by someone picked by how much they like that hour.
fn rides_from(s: i64, out: &mut Vec<Ride>) {
    let all = people();
    let hour = hour_at(s * SLOT_S);
    let mut liked = Vec::with_capacity(all.len());
    let mut total = 0.0;
    for p in all {
        total += likes(p, hour);
        liked.push(total);
    }
    let mut random = seeded(SESSIONS, s, 0, 0);
    let wanted = others_at(hour) as f64 * RATE_SCALE / RIDE_SLOTS;
    let n = wanted.floor() as i64 + i64::from(random.double_half_open(0.0, 1.0) < wanted.fract());
    for _ in 0..n {
        let x = random.double_half_open(0.0, total);
        let person = &all[liked.partition_point(|&c| c <= x).min(all.len() - 1)];
        let on_at = s * SLOT_S + random.next_below(SLOT_S as u64) as i64;
        let off_at = on_at + (person.minutes * random.double_closed(0.7, 1.2)).round() as i64 * 60;
        let start = random.double_half_open(0.0, 1.0);
        let friends = match random.next_below(20) {
            0..=14 => 0,
            15..=17 => 1,
            _ => 2,
        };
        let route = route_for(person, hour, &mut random);
        // Two in five ride a loop the other way round, so on most roads riders come at you too.
        let reverse = RIDDEN.iter().any(|r| r.id == route && r.reversible()) && random.next_below(5) < 2;
        out.push(Ride { person, route, reverse, on_at, off_at, start, friends });
    }
}

impl Lobby {
    /// Who's riding on Aeolia at unix second `at`, as the backend works it out.
    pub fn at(at: i64) -> Self {
        let mut riding = HashSet::new();
        let mut riders = vec![];
        for (k, pacer) in PACERS.iter().enumerate() {
            for s in group_at(k, at, &riding) {
                riding.insert(s.person.id);
                riders.push(rider(s.person, pacer.route_id, false, s.on_at, s.off_at, 0.0, Some(pacer.id)));
            }
        }
        let now = at.div_euclid(SLOT_S);
        let mut rides = vec![];
        for s in now - LOOKBACK_SLOTS..=now {
            rides_from(s, &mut rides);
        }
        let all = people();
        // The latest ride first: someone out twice is on their second.
        for ride in rides.iter().rev().filter(|r| r.on_at <= at && at < r.off_at) {
            if !riding.insert(ride.person.id) {
                continue;
            }
            let person = ride.person;
            riders.push(rider(person, ride.route, ride.reverse, ride.on_at, ride.off_at, ride.start, None));
            // Out with a friend or two of about their level, on the same ride.
            let pool: Vec<&Person> =
                all.iter().filter(|p| p.watts_per_kg >= person.watts_per_kg * 0.85 && p.watts_per_kg <= person.watts_per_kg * 1.15).collect();
            let mut random = seeded(FRIENDS, person.id, ride.on_at, 0);
            for _ in 0..ride.friends {
                let friend = pool[random.next_below(pool.len() as u64) as usize];
                if riding.insert(friend.id) {
                    riders.push(rider(friend, ride.route, ride.reverse, ride.on_at, ride.off_at, ride.start, Some(person.id)));
                }
            }
        }
        Lobby { at, riding: PACERS.len() + riders.len(), riders }
    }
}
