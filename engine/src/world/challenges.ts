// Zephyr Ride's community challenges: a distance for the week (or the year's end), a Route of the Week and a Climb of
// the Week, worked out from the clock alone so every client sees the same ones at the same moment. The backend serves
// them (GET /api/world/challenges) and awards each rider's progress from their uploaded rides; ZephyrKit's
// WorldChallenges works out the same definitions offline (a golden keeps the two equal).

export type ChallengeKind = "distance" | "route" | "climb";

export interface Challenge {
  id: string;
  kind: ChallengeKind;
  title: string;
  detail: string;
  /** ISO instants, UTC: from the week's Monday (or the period's first day) to the next. */
  starts: string;
  ends: string;
  target: number;
  unit: "km" | "laps" | "ascents";
  routeID?: string;
  /** The climb's segment, for a Climb of the Week. */
  segmentID?: string;
  /** The simulated lobby's riders taking part; the backend adds real sign-ups. */
  participants: number;
}

/** The lobby's roster (`PEOPLE` in people.ts, kept here so the web's offline week doesn't bundle the roster). */
export const CHALLENGE_ROSTER = 3000;
const WEEK_S = 604_800;
/** 1970-01-05 00:00 UTC, a Monday: weeks run Monday to Monday in UTC, the same moment for everyone. */
const MONDAY_S = 345_600;
const DAY_S = 86_400;

/** Aeolia's loops a Route of the Week picks from, with their names (the golden test checks them against world.json). */
export const WEEKLY_ROUTES: [id: string, name: string][] = [
  ["polder-loop", "Polder Loop"], ["windmill-run", "Windmill Run"], ["mills-and-marsh", "Mills and Marsh"],
  ["newland-ring", "Newland Ring"], ["harbour-loop", "Harbour Loop"], ["cliffs-and-vines", "Cliffs and Vines"],
  ["lighthouse-loop", "Lighthouse Loop"], ["north-coast", "North Coast"], ["two-bays", "Two Bays"],
  ["polder-classic", "Polder Classic"], ["tern-isle", "Tern Isle"], ["beech-hills", "Hedgerow Hills"], ["ridgeway", "Ridgeway"],
  ["valley-circuit", "Valley Circuit"], ["pinewood-gravel", "Pinewood Gravel"], ["chapel-circuit", "Chapel Circuit"],
  ["three-walls", "Three Walls"], ["old-isle", "Old Isle"], ["gull-head", "Gull Head"], ["col-du-vent", "Col du Vent"],
  ["high-passes", "High Passes"],
];

/** The climbs a Climb of the Week picks from: segment, name, and the route that rides it. */
export const WEEKLY_CLIMBS: [segmentID: string, name: string, routeID: string][] = [
  ["fort-street", "Fort Street", "harbour-crit"], ["cobblers-wall", "Cobbler's Wall", "polder-classic"],
  ["beacon-hill", "Beacon Hill", "beacon-loop"], ["chapel-wall", "Chapel Wall", "chapel-circuit"],
  ["isle-hill", "Isle Hill", "old-isle"], ["gull-head", "Gull Head", "gull-head"],
  ["col-du-vent-south", "Col du Vent, south side", "col-du-vent"], ["col-du-vent-north", "Col du Vent, north side", "the-long-road"],
  ["ventoux-bedoin", "Mont Ventoux", "ventoux-bedoin"], ["alpe-dhuez", "Alpe d'Huez", "alpe-dhuez"],
  ["stelvio-prato", "Passo dello Stelvio", "stelvio-prato"], ["koppenberg", "Koppenberg", "koppenberg"],
];

export const WEEKLY_KM = [100, 150, 200, 250];
/** The year's end: 500 km from 24 to 31 December. */
export const YEAR_END_KM = 500;
/** The share of the lobby's roster who take part, by kind, once the week is through. */
export const TAKE_UP: Record<ChallengeKind, number> = { distance: 0.38, route: 0.22, climb: 0.17 };

/** FNV-1a over the text's UTF-16 units, 32-bit, so ZephyrKit's port picks the same. */
export function challengeHash(text: string): number {
  let h = 0x811c9dc5;
  for (let i = 0; i < text.length; i++) {
    h ^= text.charCodeAt(i);
    h = Math.imul(h, 0x01000193) >>> 0;
  }
  return h >>> 0;
}

const iso = (s: number) => new Date(s * 1000).toISOString().replace(".000Z", "Z");

/** Riders of the roster in by `at`: more join as the week goes on, a little more or less each challenge. */
export function simulatedParticipants(id: string, kind: ChallengeKind, starts: number, ends: number, at: number): number {
  const minute = Math.floor(at / 60) * 60;
  const elapsed = Math.min(1, Math.max(0, (minute - starts) / (ends - starts)));
  const jitter = 0.9 + (0.2 * (challengeHash(id) % 1000)) / 1000;
  return Math.round(CHALLENGE_ROSTER * TAKE_UP[kind] * (0.3 + 0.7 * Math.sqrt(elapsed)) * jitter);
}

function yearEnd(at: number): { starts: number; ends: number; year: number } | undefined {
  const year = new Date(at * 1000).getUTCFullYear();
  const starts = Date.UTC(year, 11, 24) / 1000;
  const ends = Date.UTC(year + 1, 0, 1) / 1000;
  return at >= starts && at < ends ? { starts, ends, year } : undefined;
}

/** The challenges running at unix second `at`: the distance one first, then the route, then the climb. */
export function challengesAt(at: number): Challenge[] {
  at = Math.floor(at);
  const week = Math.floor((at - MONDAY_S) / WEEK_S);
  const starts = MONDAY_S + week * WEEK_S;
  const ends = starts + WEEK_S;
  const make = (c: Omit<Challenge, "participants" | "starts" | "ends">, from = starts, to = ends): Challenge => ({
    ...c, starts: iso(from), ends: iso(to), participants: simulatedParticipants(c.id, c.kind, from, to, at),
  });
  const festive = yearEnd(at);
  const km = WEEKLY_KM[challengeHash(`distance:${week}`) % WEEKLY_KM.length]!;
  const distance = festive
    ? make({ id: `year-end-${festive.year}`, kind: "distance", title: `Year's End ${YEAR_END_KM}`,
      detail: `Ride ${YEAR_END_KM} km between 24 and 31 December.`, target: YEAR_END_KM, unit: "km" }, festive.starts, festive.ends)
    : make({ id: `distance-w${week}`, kind: "distance", title: `${km} km this week`, detail: `Ride ${km} km by Sunday night.`,
      target: km, unit: "km" });
  const [routeID, routeName] = WEEKLY_ROUTES[challengeHash(`route:${week}`) % WEEKLY_ROUTES.length]!;
  const [segmentID, climbName, climbRoute] = WEEKLY_CLIMBS[challengeHash(`climb:${week}`) % WEEKLY_CLIMBS.length]!;
  return [
    distance,
    make({ id: `route-w${week}`, kind: "route", title: routeName, detail: `Route of the Week: ride a full lap of ${routeName}.`,
      target: 1, unit: "laps", routeID }),
    make({ id: `climb-w${week}`, kind: "climb", title: climbName, detail: `Climb of the Week: ride ${climbName} to the top.`,
      target: 1, unit: "ascents", routeID: climbRoute, segmentID }),
  ];
}

/** Days left of `challenge` at unix second `at`, counting today. */
export const challengeDaysLeft = (challenge: Challenge, at: number): number =>
  Math.max(0, Math.ceil((Date.parse(challenge.ends) / 1000 - at) / DAY_S));
