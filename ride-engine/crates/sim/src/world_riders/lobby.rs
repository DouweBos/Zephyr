//! Aeolia's lobby: who's riding right now, the same for everyone who asks at the same moment, as if they were real
//! players. The backend serves it (`GET /api/world/lobby`, from `engine/src/world/lobby.ts`); offline the engine
//! works out the same lobby here from the clock alone, bit for bit (`tests/lobby_golden.rs` replays the backend's).

use serde::{Deserialize, Serialize};

use super::people::{Habit, Person, likes, people};
use super::pacers::PACERS;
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

/// Rides start in 10-minute slots; the longest lasts 3 hours.
pub const SLOT_S: i64 = 600;
const LOOKBACK_SLOTS: i64 = 19;
/// How many ride besides the pacers' groups: fewest round 6:30, most round 18:30.
pub const OTHERS: (usize, usize) = (60, 80);
pub const FOLLOWERS: (usize, usize) = (8, 15);
const FOLLOWERS_MEAN: f64 = 11.5;
const RIDE_SLOTS: f64 = 8.55;
const STINT_SLOTS: f64 = 7.0;
const RATE_SCALE: f64 = 1.33;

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

fn likes_sum(hour: f64) -> f64 {
    people().iter().fold(0.0, |sum, p| sum + likes(p, hour))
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

fn group_at(k: usize, at: i64, riding: &[i64]) -> Vec<Stint> {
    let pool: Vec<&Person> = candidates(PACERS[k].watts_per_kg).into_iter().filter(|p| !riding.contains(&p.id)).collect();
    let rate = FOLLOWERS_MEAN / (pool.len().max(1) as f64 * STINT_SLOTS);
    let now = at.div_euclid(SLOT_S);
    let mut stints = vec![];
    for &person in &pool {
        let mut best = None;
        for s in now - LOOKBACK_SLOTS..=now {
            let mut random = seeded(GROUPS, k as i64 + 1, person.id, s);
            if random.double_half_open(0.0, 1.0) >= rate {
                continue;
            }
            let on_at = s * SLOT_S + random.next_below(SLOT_S as u64) as i64;
            let off_at = on_at + random.int_closed(20, 120) * 60;
            if on_at <= at && at < off_at {
                best = Some(Stint { person, on_at, off_at });
            }
        }
        stints.extend(best);
    }
    stints.sort_by(|a, b| a.on_at.cmp(&b.on_at).then(a.person.id.cmp(&b.person.id)));
    stints.truncate(FOLLOWERS.1);
    if stints.len() < FOLLOWERS.0 {
        // A quiet hour's regulars, the same for the whole hour.
        let hour = at.div_euclid(3600);
        let mut rest: Vec<&Person> = pool.into_iter().filter(|p| !stints.iter().any(|s| s.person.id == p.id)).collect();
        let mut random = seeded(FILL, k as i64 + 1, hour, 0);
        while stints.len() < FOLLOWERS.0 && !rest.is_empty() {
            let person = rest.remove(random.next_below(rest.len() as u64) as usize);
            stints.push(Stint { person, on_at: hour * 3600, off_at: hour * 3600 + 3600 });
        }
    }
    stints
}

fn rider(p: &Person, route_id: &str, on_at: i64, off_at: i64, start_fraction: f64, leader: Option<i64>) -> LobbyRider {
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
    }
}

impl Lobby {
    /// Who's riding on Aeolia at unix second `at`, as the backend works it out.
    pub fn at(at: i64) -> Self {
        let mut riding: Vec<i64> = vec![];
        let mut riders = vec![];
        for (k, pacer) in PACERS.iter().enumerate() {
            for s in group_at(k, at, &riding) {
                riding.push(s.person.id);
                riders.push(rider(s.person, pacer.route_id, s.on_at, s.off_at, 0.0, Some(pacer.id)));
            }
        }
        let now = at.div_euclid(SLOT_S);
        let mut rates: Vec<(f64, f64)> = vec![];
        let all = people();
        for person in all {
            if riding.contains(&person.id) {
                continue;
            }
            let mut best = None;
            for s in now - LOOKBACK_SLOTS..=now {
                let hour = hour_at(s * SLOT_S);
                let rate = match rates.iter().find(|r| r.0 == hour) {
                    Some(r) => r.1,
                    None => {
                        let r = others_at(hour) as f64 * RATE_SCALE / (RIDE_SLOTS * likes_sum(hour));
                        rates.push((hour, r));
                        r
                    }
                };
                let mut random = seeded(SESSIONS, person.id, s, 0);
                if random.double_half_open(0.0, 1.0) >= likes(person, hour) * rate {
                    continue;
                }
                let on_at = s * SLOT_S + random.next_below(SLOT_S as u64) as i64;
                let off_at = on_at + (person.minutes * random.double_closed(0.7, 1.2)).round() as i64 * 60;
                let start = random.double_half_open(0.0, 1.0);
                let friends = match random.next_below(20) {
                    0..=16 => 0,
                    17 | 18 => 1,
                    _ => 2,
                };
                if on_at <= at && at < off_at {
                    best = Some((on_at, off_at, start, friends));
                }
            }
            let Some((on_at, off_at, start, friends)) = best else { continue };
            riding.push(person.id);
            riders.push(rider(person, person.route, on_at, off_at, start, None));
            // Out with a friend or two of about their level, on the same ride.
            let mut random = seeded(FRIENDS, person.id, on_at, 0);
            for _ in 0..friends {
                let pool: Vec<&Person> = all
                    .iter()
                    .filter(|p| !riding.contains(&p.id) && p.watts_per_kg >= person.watts_per_kg * 0.85 && p.watts_per_kg <= person.watts_per_kg * 1.15)
                    .collect();
                if pool.is_empty() {
                    break;
                }
                let friend = pool[random.next_below(pool.len() as u64) as usize];
                riding.push(friend.id);
                riders.push(rider(friend, person.route, on_at, off_at, start, Some(person.id)));
            }
        }
        Lobby { at, riding: PACERS.len() + riders.len(), riders }
    }
}
