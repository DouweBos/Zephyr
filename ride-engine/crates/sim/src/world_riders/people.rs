//! The people who ride Aeolia: a seeded roster that's the same every day, so names come round again. Each has a
//! country, a kit and build, a level and habits: the route they like, how long and at what hour they usually ride.
//! The backend draws the same roster (engine/src/world/people.ts); `tests/lobby_golden.rs` keeps them equal.

use std::sync::OnceLock;

use crate::rng::SeededRandom;

/// How many people ride Aeolia between them.
pub const PEOPLE: usize = 3000;
/// World riders' ids start here, pacers' at `PACER_IDS`; you're 0 and an event's field counts up from 1.
pub const PERSON_IDS: i64 = 1000;
const SEED: u64 = 0xAE01_1A00_2026;
pub const WKG_RANGE: (f64, f64) = (1.5, 4.5);

/// How a rider rides beyond their W/kg.
#[derive(Debug, Clone, Copy, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Habit {
    /// The same effort everywhere, as the grade shapes it.
    Steady,
    /// Eases to 70% up anything over 5%.
    SitsUp,
    /// Goes for the line over the last 250 m of a sprint segment on their route.
    Sprinter,
    /// Hangs on a group they catch for a while, then drops off.
    Hanger,
    /// Rides hard and passes everyone, never sitting in.
    Hammer,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Person {
    pub id: i64,
    pub name: String,
    pub country: &'static str,
    pub kg: f64,
    pub watts_per_kg: f64,
    /// Their build (Zephyr World's bodies by index) and kit, which picks the drawn rider they ride as.
    pub build: u8,
    pub kit: u8,
    pub habit: Habit,
    pub route: &'static str,
    /// A usual ride's length, and the hour of the day they like to ride.
    pub minutes: f64,
    pub hour: f64,
}

const FIRST: [&str; 64] = [
    "Anna", "Bas", "Chloé", "Daan", "Emma", "Finn", "Greta", "Hugo", "Ilse", "Jonas", "Kaja", "Lars", "Mila", "Niels",
    "Olga", "Pablo", "Quinn", "Rosa", "Sven", "Tess", "Ugo", "Vera", "Wout", "Xenia", "Yusuf", "Zoë", "Amaru", "Beatriz",
    "Cian", "Dagny", "Emil", "Fatima", "Gil", "Hanne", "Ivo", "Jet", "Kofi", "Lotte", "Mateo", "Nadia", "Oisín", "Petra",
    "Rafael", "Saskia", "Timo", "Uma", "Viktor", "Wren", "Ayla", "Bruno", "Carla", "Dries", "Eva", "Fleur", "Gaspard",
    "Hiro", "Iris", "Joris", "Kim", "Luca", "Maren", "Noah", "Ottilie", "Pim",
];
const LAST: [&str; 64] = [
    "Abbink", "Bakker", "Castell", "Dekker", "Engel", "Fournier", "Gallo", "Hendriks", "Ivanova", "Jansen", "Kowalski",
    "Lindgren", "Moreau", "Nakamura", "Okafor", "Peeters", "Quist", "Rossi", "Sørensen", "Tanaka", "Ulrich", "Visser",
    "Wójcik", "Yilmaz", "Zwart", "Andersen", "Brandt", "Costa", "Dubois", "Eriksen", "Fischer", "García", "Holm",
    "Ibarra", "Jensen", "Kuipers", "Laurent", "Meijer", "Novak", "O'Brien", "Petit", "Ramos", "Schmidt", "Thomsen",
    "Van Dijk", "Weber", "Bos", "Claes", "De Vries", "Esposito", "Flynn", "Grünewald", "Haas", "Iversen", "Kaya",
    "Lambert", "Mertens", "Nilsson", "Ortega", "Pauwels", "Riva", "Smit", "Torres", "Willems",
];
/// Countries by how often they turn up: the Low Countries and their neighbours most.
const COUNTRIES: [(&str, u32); 22] = [
    ("NL", 22), ("BE", 12), ("DE", 10), ("GB", 9), ("FR", 8), ("US", 7), ("DK", 4), ("ES", 4), ("IT", 4), ("NO", 3),
    ("SE", 3), ("AU", 3), ("CA", 3), ("PL", 2), ("IE", 2), ("CH", 2), ("AT", 2), ("JP", 2), ("CO", 2), ("PT", 1),
    ("NZ", 1), ("ZA", 1),
];
/// The kits the drawn riders wear, and their builds (Zephyr World's four bodies).
pub const KITS: u8 = 39;
const BUILDS: u8 = 4;

fn weighted<'a>(random: &mut SeededRandom, items: &'a [(&'static str, u32)]) -> &'static str {
    let total: u32 = items.iter().map(|i| i.1).sum();
    let mut pick = random.next_below(total as u64) as u32;
    for (item, weight) in items {
        if pick < *weight {
            return item;
        }
        pick -= weight;
    }
    items[0].0
}

/// A favourite route, the island's roads evenly (`Ridden::even`).
fn weighted_route(random: &mut SeededRandom) -> &'static str {
    let total: u32 = super::RIDDEN.iter().map(|r| r.even).sum();
    let mut pick = random.next_below(total as u64) as u32;
    for r in &super::RIDDEN {
        if pick < r.even {
            return r.id;
        }
        pick -= r.even;
    }
    super::RIDDEN[0].id
}

/// Everyone, the same every time.
pub fn people() -> &'static [Person] {
    static ALL: OnceLock<Vec<Person>> = OnceLock::new();
    ALL.get_or_init(|| {
        let mut random = SeededRandom::new(SEED);
        let mut taken = std::collections::HashSet::new();
        (0..PEOPLE)
            .map(|k| {
                let name = loop {
                    let n = format!("{} {}", random.pick(&FIRST).unwrap(), random.pick(&LAST).unwrap());
                    if taken.insert(n.clone()) {
                        break n;
                    }
                };
                let country = weighted(&mut random, &COUNTRIES);
                let kg = random.double_closed(52.0, 92.0);
                // Most ride round 2.5 W/kg, fewer up towards 4.5.
                let u = (random.double_closed(0.0, 1.0) + random.double_closed(0.0, 1.0)) / 2.0;
                let watts_per_kg = WKG_RANGE.0 + (WKG_RANGE.1 - WKG_RANGE.0) * u * u.sqrt();
                let habit = match random.int_half_open(0, 20) {
                    0..=10 => Habit::Steady,
                    11..=13 => Habit::SitsUp,
                    14..=15 => Habit::Sprinter,
                    16..=18 => Habit::Hanger,
                    _ => Habit::Hammer,
                };
                let hour = match random.int_half_open(0, 20) {
                    0..=4 => random.double_closed(6.0, 9.0),
                    5..=7 => random.double_closed(11.0, 14.0),
                    8..=16 => random.double_closed(17.0, 21.0),
                    _ => random.double_closed(0.0, 24.0),
                };
                Person {
                    id: PERSON_IDS + k as i64,
                    name,
                    country,
                    kg: kg.round(),
                    watts_per_kg: (watts_per_kg * 10.0).round() / 10.0,
                    build: random.next_below(BUILDS as u64) as u8,
                    kit: random.next_below(KITS as u64) as u8,
                    habit,
                    route: weighted_route(&mut random),
                    minutes: random.double_closed(30.0, 150.0).round(),
                    hour: (hour * 4.0).round() / 4.0,
                }
            })
            .collect()
    })
}

/// How likely someone who likes `hour` rides at `now` (hours), by how far apart they are round the clock: plain
/// arithmetic, so the backend's TypeScript lobby works it out to the bit.
pub fn likes(person: &Person, now: f64) -> f64 {
    let gap = ((person.hour - now).rem_euclid(24.0)).min((now - person.hour).rem_euclid(24.0));
    1.0 / (1.0 + gap * gap / 4.0) + 0.05
}

/// A country code as the roster's own string, for riders the backend's lobby names.
pub fn country(code: &str) -> &'static str {
    COUNTRIES.iter().map(|c| c.0).find(|c| *c == code).unwrap_or("")
}
