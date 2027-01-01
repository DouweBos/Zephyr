// Aeolia's lobby: who's riding right now, the same for everyone who asks at the same moment, as if they were real
// players. Worked out from the clock alone: the pacers' groups (8–15 each, riders joining and leaving), 300–420 others
// on their own or with a friend or two, by the hour, on every route of the island and some loops the other way round. The backend serves it (GET /api/world/lobby); the ride engine
// moves the riders from it, and works out the same lobby itself offline (sim::world_riders::lobby; a golden keeps the
// two equal).
import { u64 } from "../core/swift";
import { SeededRandom } from "../events/schedule";
import { type Habit, type Person, euclid, likes, people } from "./people";
import { RIDDEN, type Ridden, popularity, reversible } from "./routes";

export interface Pacer {
  id: number;
  name: string;
  country: string;
  wattsPerKg: number;
  routeID: string;
  /** Their kit's colour up the ladder, 0 to 5. */
  look: number;
}

export const PACER_IDS = 900;
export const PACERS: Pacer[] = [
  { id: 900, name: "Wren Calloway", country: "NL", wattsPerKg: 1.5, routeID: "polder-ring", look: 0 },
  { id: 901, name: "Ansel Hart", country: "GB", wattsPerKg: 2.2, routeID: "harbour-loop", look: 1 },
  { id: 902, name: "Marit Dahl", country: "NO", wattsPerKg: 2.8, routeID: "windmill-run", look: 2 },
  { id: 903, name: "Oren Vale", country: "US", wattsPerKg: 3.3, routeID: "ridgeway", look: 3 },
  { id: 904, name: "Juno Pell", country: "BE", wattsPerKg: 3.8, routeID: "lighthouse-loop", look: 4 },
  { id: 905, name: "Tavi Rook", country: "IT", wattsPerKg: 4.3, routeID: "col-du-vent", look: 5 },
];

/** Someone riding now: who they are, their route, when they logged on and off, and whom they ride with. */
export interface LobbyRider {
  id: number;
  name: string;
  country: string;
  kg: number;
  wattsPerKg: number;
  build: number;
  kit: number;
  habit: Habit;
  routeID: string;
  /** Unix seconds. */
  onAt: number;
  offAt: number;
  /** Where on their route they logged on, as a share of its length. */
  startFraction: number;
  /** A pacer's id for a pacer's group, a person's for a friend riding with them. */
  leader: number | null;
  /** Riding their route the other way round. */
  reverse: boolean;
}

export interface Lobby {
  /** Unix seconds. */
  at: number;
  /** Everyone riding, pacers included (not you). */
  riding: number;
  pacers: Pacer[];
  riders: LobbyRider[];
}

/** Rides start in 10-minute slots; the longest lasts 3 hours. */
export const SLOT_S = 600;
const LOOKBACK_SLOTS = 19;
/** How many ride besides the pacers' groups: fewest round 6:30, most round 18:30. */
export const OTHERS: [number, number] = [360, 480];
export const FOLLOWERS: [number, number] = [8, 15];
const FOLLOWERS_MEAN = 11.5;
/** A free ride's mean length in slots: 90 minutes on average, times 0.7–1.2. */
const RIDE_SLOTS = 8.55;
/** A group stint's mean length in slots: 20–120 minutes. */
const STINT_SLOTS = 7;
/** Rides a slot starts for each rider `othersAt` asks for: friends add riders, a second ride of someone's takes one. */
const RATE_SCALE = 0.86;
/** One ride in this many is on the rider's favourite route; the rest go where the island is busy at that hour. */
const FAVOURITE = 3;
/** How many ride spread evenly over the roads (`Ridden.even`) for each who rides where it's popular. */
const FLOOR = 3;

const SESSIONS = 0x5e55_1015n;
const GROUPS = 0x6a0c_e125n;
const FILL = 0xf111_0000n;
const FRIENDS = 0xf41e_4d50n;
const C1 = 0x9e3779b97f4a7c15n;
const C2 = 0xbf58476d1ce4e5b9n;
const C3 = 0x94d049bb133111ebn;

function seeded(base: bigint, a: number, b: number, c: number): SeededRandom {
  const s = u64.xor(u64.xor(u64.xor(base, u64.mul(u64.from(a), C1)), u64.mul(u64.from(b), C2)), u64.mul(u64.from(c), C3));
  return new SeededRandom(s);
}

/** The hour of day at unix second `t`. */
export const hourAt = (t: number): number => euclid(t, 86_400) / 3600;

/** How many others ride at `hour`, rising and falling evenly between 06:30 and 18:30. */
export function othersAt(hour: number): number {
  const d = euclid(hour - 18.5, 24);
  const busy = 1 - Math.min(d, 24 - d) / 12;
  return Math.round(OTHERS[0] + (OTHERS[1] - OTHERS[0]) * busy);
}

/**
 * The route a ride of `person`'s at `hour` takes: their favourite, or where it's busy, likelier in the favourite's
 * part of the island.
 */
function routeFor(person: Person, hour: number, random: SeededRandom): string {
  if (random.below(FAVOURITE) === 0) return person.routeID;
  const near = RIDDEN.find((r) => r.id === person.routeID)?.style;
  // Popularity by length, so a long route is as busy along its road as a short one.
  const weight = (r: Ridden) => (r.km * popularity(r, hour) + FLOOR * r.even) * (r.style === near ? 1.5 : 1);
  const total = RIDDEN.reduce((t, r) => t + weight(r), 0);
  let roll = random.doubleHalfOpen(0, total);
  for (const r of RIDDEN) {
    roll -= weight(r);
    if (roll < 0) return r.id;
  }
  return RIDDEN[RIDDEN.length - 1]!.id;
}

/** Those who hold a pacer's pace easily: a little under it (they hang on) up to well over, never a hammer. */
export function candidates(pacer: Pacer): Person[] {
  return people().filter((p) => p.wattsPerKg >= pacer.wattsPerKg * 0.85 && p.wattsPerKg <= pacer.wattsPerKg * 1.6 && p.habit !== "hammer");
}

interface Stint { person: Person; onAt: number; offAt: number }

/** A pacer's group: one or two riders join each slot, stay 20 minutes to two hours, and leave. */
function groupAt(k: number, at: number, riding: Set<number>): Stint[] {
  const pool = candidates(PACERS[k]!);
  const joins = FOLLOWERS_MEAN / STINT_SLOTS;
  const now = Math.floor(at / SLOT_S);
  let stints: Stint[] = [];
  for (let s = now - LOOKBACK_SLOTS; s <= now; s++) {
    const random = seeded(GROUPS, k + 1, s, 0);
    const n = Math.floor(joins) + (random.doubleHalfOpen(0, 1) < joins - Math.trunc(joins) ? 1 : 0);
    for (let j = 0; j < n; j++) {
      const person = pool[random.below(pool.length)]!;
      const onAt = s * SLOT_S + random.below(SLOT_S);
      const offAt = onAt + random.closed(20, 120) * 60;
      if (onAt <= at && at < offAt && !riding.has(person.id)) {
        // A later stint of theirs is the one they're on.
        stints = stints.filter((x) => x.person.id !== person.id);
        stints.push({ person, onAt, offAt });
      }
    }
  }
  stints.sort((a, b) => a.onAt - b.onAt || a.person.id - b.person.id);
  const kept = stints.slice(0, FOLLOWERS[1]);
  if (kept.length < FOLLOWERS[0]) {
    // A quiet hour's regulars, the same for the whole hour.
    const hour = Math.floor(at / 3600);
    const rest = pool.filter((p) => !riding.has(p.id) && !kept.some((s) => s.person.id === p.id));
    const random = seeded(FILL, k + 1, hour, 0);
    while (kept.length < FOLLOWERS[0] && rest.length > 0) {
      const [person] = rest.splice(random.below(rest.length), 1);
      kept.push({ person: person!, onAt: hour * 3600, offAt: hour * 3600 + 3600 });
    }
  }
  return kept;
}

function rider(p: Person, routeID: string, reverse: boolean, onAt: number, offAt: number, startFraction: number, leader: number | null): LobbyRider {
  return {
    id: p.id, name: p.name, country: p.country, kg: p.kg, wattsPerKg: p.wattsPerKg, build: p.build, kit: p.kit, habit: p.habit,
    routeID, onAt, offAt, startFraction, leader, reverse,
  };
}

interface Ride { person: Person; route: string; reverse: boolean; onAt: number; offAt: number; start: number; friends: number }

/** The rides slot `s` starts: as many as its hour wants, each by someone picked by how much they like that hour. */
function ridesFrom(s: number, out: Ride[]): void {
  const all = people();
  const hour = hourAt(s * SLOT_S);
  const liked: number[] = [];
  let total = 0;
  for (const p of all) {
    total += likes(p, hour);
    liked.push(total);
  }
  const random = seeded(SESSIONS, s, 0, 0);
  const wanted = (othersAt(hour) * RATE_SCALE) / RIDE_SLOTS;
  const n = Math.floor(wanted) + (random.doubleHalfOpen(0, 1) < wanted - Math.trunc(wanted) ? 1 : 0);
  for (let j = 0; j < n; j++) {
    const x = random.doubleHalfOpen(0, total);
    // The first whose running total passes x.
    let lo = 0;
    let hi = liked.length;
    while (lo < hi) {
      const mid = (lo + hi) >> 1;
      if (liked[mid]! <= x) lo = mid + 1;
      else hi = mid;
    }
    const person = all[Math.min(lo, all.length - 1)]!;
    const onAt = s * SLOT_S + random.below(SLOT_S);
    const offAt = onAt + Math.round(person.minutes * random.doubleClosed(0.7, 1.2)) * 60;
    const start = random.doubleHalfOpen(0, 1);
    const roll = random.below(20);
    const friends = roll <= 14 ? 0 : roll <= 17 ? 1 : 2;
    const route = routeFor(person, hour, random);
    // Two in five ride a loop the other way round, so on most roads riders come at you too.
    const ridden = RIDDEN.find((r) => r.id === route);
    const reverse = ridden !== undefined && reversible(ridden) && random.below(5) < 2;
    out.push({ person, route, reverse, onAt, offAt, start, friends });
  }
}

/** Who's riding on Aeolia at unix second `at` (whole seconds). */
export function lobbyAt(at: number): Lobby {
  at = Math.floor(at);
  const riding = new Set<number>();
  const riders: LobbyRider[] = [];
  PACERS.forEach((pacer, k) => {
    for (const s of groupAt(k, at, riding)) {
      riding.add(s.person.id);
      riders.push(rider(s.person, pacer.routeID, false, s.onAt, s.offAt, 0, pacer.id));
    }
  });
  const now = Math.floor(at / SLOT_S);
  const rides: Ride[] = [];
  for (let s = now - LOOKBACK_SLOTS; s <= now; s++) ridesFrom(s, rides);
  const all = people();
  // The latest ride first: someone out twice is on their second.
  for (let i = rides.length - 1; i >= 0; i--) {
    const ride = rides[i]!;
    if (!(ride.onAt <= at && at < ride.offAt) || riding.has(ride.person.id)) continue;
    const person = ride.person;
    riding.add(person.id);
    riders.push(rider(person, ride.route, ride.reverse, ride.onAt, ride.offAt, ride.start, null));
    // Out with a friend or two of about their level, on the same ride.
    const pool = all.filter((p) => p.wattsPerKg >= person.wattsPerKg * 0.85 && p.wattsPerKg <= person.wattsPerKg * 1.15);
    const random = seeded(FRIENDS, person.id, ride.onAt, 0);
    for (let f = 0; f < ride.friends; f++) {
      const friend = pool[random.below(pool.length)]!;
      if (riding.has(friend.id)) continue;
      riding.add(friend.id);
      riders.push(rider(friend, ride.route, ride.reverse, ride.onAt, ride.offAt, ride.start, person.id));
    }
  }
  return { at, riding: PACERS.length + riders.length, pacers: PACERS, riders };
}

const KUDOS = 0x6b0d_05n;

/**
 * Whether rider `to`, given a thumbs-up by `from` at unix second `at`, gives one back, and how many seconds later:
 * now and then (one in three), as people in a real lobby do. Null when they don't or aren't riding.
 */
export function kudosBack(from: string, to: number, at: number): { id: number; inSeconds: number } | null {
  const lobby = lobbyAt(at);
  if (!lobby.riders.some((r) => r.id === to)) return null;
  let h = 0;
  for (const c of from) h = (h * 31 + c.charCodeAt(0)) >>> 0;
  const random = seeded(KUDOS, h, to, Math.floor(at / 60));
  if (random.below(3) !== 0) return null;
  return { id: to, inSeconds: random.closed(4, 40) };
}
