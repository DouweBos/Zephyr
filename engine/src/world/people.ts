// The people who ride Aeolia: a seeded roster that's the same every day, so names come round again. Each has a country,
// a kit and build, a level and habits: the route they like, how long and at what hour they usually ride. The ride
// engine draws the same roster for its offline lobby (ride-engine sim::world_riders::people); a golden keeps them equal.
import { u64 } from "../core/swift";
import { SeededRandom } from "../events/schedule";

export const PEOPLE = 300;
/** World riders' ids start here, pacers' at `PACER_IDS`; you're 0 and an event's field counts up from 1. */
export const PERSON_IDS = 1000;
const SEED = 0xae011a002026n;
export const WKG_RANGE: [number, number] = [1.5, 4.5];

export type Habit = "steady" | "sitsUp" | "sprinter" | "hanger" | "hammer";

export interface Person {
  id: number;
  name: string;
  country: string;
  kg: number;
  wattsPerKg: number;
  /** Zephyr World's bodies by index, and the kit that picks the drawn rider they ride as. */
  build: number;
  kit: number;
  habit: Habit;
  routeID: string;
  /** A usual ride's length in minutes, and the hour they like to ride (to the quarter). */
  minutes: number;
  hour: number;
}

/** The routes the world's riders ride: loops all over Aeolia, the pacers' among them. */
export const WORLD_ROUTES = [
  "polder-ring", "polder-loop", "windmill-run", "newland-ring", "harbour-crit", "harbour-loop", "lighthouse-loop",
  "north-coast", "cliffs-and-vines", "beech-hills", "ridgeway", "valley-circuit", "pinewood-gravel", "beacon-loop",
  "chapel-circuit", "col-du-vent", "high-passes", "old-isle", "gull-head", "tern-isle",
] as const;

const FIRST = [
  "Anna", "Bas", "Chloé", "Daan", "Emma", "Finn", "Greta", "Hugo", "Ilse", "Jonas", "Kaja", "Lars", "Mila", "Niels",
  "Olga", "Pablo", "Quinn", "Rosa", "Sven", "Tess", "Ugo", "Vera", "Wout", "Xenia", "Yusuf", "Zoë", "Amaru", "Beatriz",
  "Cian", "Dagny", "Emil", "Fatima", "Gil", "Hanne", "Ivo", "Jet", "Kofi", "Lotte", "Mateo", "Nadia", "Oisín", "Petra",
  "Rafael", "Saskia", "Timo", "Uma", "Viktor", "Wren", "Ayla", "Bruno", "Carla", "Dries", "Eva", "Fleur", "Gaspard",
  "Hiro", "Iris", "Joris", "Kim", "Luca", "Maren", "Noah", "Ottilie", "Pim",
];
const LAST = [
  "Abbink", "Bakker", "Castell", "Dekker", "Engel", "Fournier", "Gallo", "Hendriks", "Ivanova", "Jansen", "Kowalski",
  "Lindgren", "Moreau", "Nakamura", "Okafor", "Peeters", "Quist", "Rossi", "Sørensen", "Tanaka", "Ulrich", "Visser",
  "Wójcik", "Yilmaz", "Zwart", "Andersen", "Brandt", "Costa", "Dubois", "Eriksen", "Fischer", "García", "Holm",
  "Ibarra", "Jensen", "Kuipers", "Laurent", "Meijer", "Novak", "O'Brien", "Petit", "Ramos", "Schmidt", "Thomsen",
  "Van Dijk", "Weber", "Bos", "Claes", "De Vries", "Esposito", "Flynn", "Grünewald", "Haas", "Iversen", "Kaya",
  "Lambert", "Mertens", "Nilsson", "Ortega", "Pauwels", "Riva", "Smit", "Torres", "Willems",
];
/** Countries by how often they turn up: the Low Countries and their neighbours most. */
const COUNTRIES: [string, number][] = [
  ["NL", 22], ["BE", 12], ["DE", 10], ["GB", 9], ["FR", 8], ["US", 7], ["DK", 4], ["ES", 4], ["IT", 4], ["NO", 3],
  ["SE", 3], ["AU", 3], ["CA", 3], ["PL", 2], ["IE", 2], ["CH", 2], ["AT", 2], ["JP", 2], ["CO", 2], ["PT", 1],
  ["NZ", 1], ["ZA", 1],
];
export const KITS = 39;
const BUILDS = 4;

function weighted(random: SeededRandom, items: [string, number][]): string {
  const total = items.reduce((t, i) => t + i[1], 0);
  let pick = random.below(total);
  for (const [item, weight] of items) {
    if (pick < weight) return item;
    pick -= weight;
  }
  return items[0]![0];
}

let all: Person[] | undefined;

/** Everyone, the same every time. */
export function people(): Person[] {
  if (all) return all;
  const random = new SeededRandom(u64.from(SEED));
  const taken = new Set<string>();
  all = [];
  for (let k = 0; k < PEOPLE; k++) {
    let name: string;
    for (;;) {
      name = `${random.pick(FIRST)} ${random.pick(LAST)}`;
      if (!taken.has(name)) break;
    }
    taken.add(name);
    const country = weighted(random, COUNTRIES);
    const kg = random.doubleClosed(52, 92);
    // Most ride round 2.5 W/kg, fewer up towards 4.5.
    const u = (random.doubleClosed(0, 1) + random.doubleClosed(0, 1)) / 2;
    const wattsPerKg = WKG_RANGE[0] + (WKG_RANGE[1] - WKG_RANGE[0]) * u * Math.sqrt(u);
    const h = random.below(20);
    const habit: Habit = h <= 10 ? "steady" : h <= 13 ? "sitsUp" : h <= 15 ? "sprinter" : h <= 18 ? "hanger" : "hammer";
    const when = random.below(20);
    const hour =
      when <= 4 ? random.doubleClosed(6, 9)
        : when <= 7 ? random.doubleClosed(11, 14)
          : when <= 16 ? random.doubleClosed(17, 21)
            : random.doubleClosed(0, 24);
    const build = random.below(BUILDS);
    const kit = random.below(KITS);
    const routeID = random.pick(WORLD_ROUTES)!;
    const minutes = random.doubleClosed(30, 150);
    all.push({
      id: PERSON_IDS + k, name, country, kg: Math.round(kg), wattsPerKg: Math.round(wattsPerKg * 10) / 10, build, kit,
      habit, routeID, minutes: Math.round(minutes), hour: Math.round(hour * 4) / 4,
    });
  }
  return all;
}

/** How likely someone who likes their hour rides at `now` (hours), by how far apart they are round the clock. */
export function likes(person: Person, now: number): number {
  const gap = Math.min(euclid(person.hour - now, 24), euclid(now - person.hour, 24));
  return 1 / (1 + (gap * gap) / 4) + 0.05;
}

/** Rust's `rem_euclid` for floats. */
export function euclid(x: number, y: number): number {
  const r = x % y;
  return r < 0 ? r + Math.abs(y) : r;
}
