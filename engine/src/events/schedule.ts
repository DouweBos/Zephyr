// Zephyr Ride's calendar (EventSchedule.swift): something starts every half hour from 06:00 to 23:30, a group ride, a
// race and a group workout in turn, each on a real route. The same day always gives the same calendar (a seeded
// generator, Swift's `Int.random(in:using:)` bit for bit); the group workouts of today's planned category ride it.
import { addSeconds, toMs } from "../core/calendar";
import type { EngineContext } from "../core/context";
import type { PlannedSession, WorkoutCategory, WorkoutTemplate } from "../core/models";
import { int, round, u64 } from "../core/swift";
import { durationMinutes } from "../library/workout";
import { estimatedSeconds, ridePhysics } from "./physics";
import type { RaceFinish, RideEvent, RideEventKind } from "./rideEvent";
import { type World, worldRoute } from "./world";

export const FIRST_HOUR = 6;
export const SLOT_MINUTES = 30;
export const SLOTS = 36;
const KINDS: RideEventKind[] = ["groupRide", "race", "groupWorkout"];

interface Series {
  name: string;
  routes: string[];
  minutes: number;
  band?: [number, number];
  finish?: RaceFinish;
}

const RACES: Series[] = [
  { name: "Harbour Crit City", routes: ["harbour-crit"], minutes: 30 },
  { name: "Polder Points Race", routes: ["polder-loop", "windmill-run", "polder-ring"], minutes: 40 },
  { name: "Cobbler's Classic", routes: ["polder-classic", "three-walls"], minutes: 50 },
  { name: "Hill Masters", routes: ["beacon-loop", "chapel-circuit", "ridgeway"], minutes: 45 },
  { name: "Coast Road Race", routes: ["harbour-loop", "lighthouse-loop", "north-coast"], minutes: 60 },
  { name: "Col du Vent Challenge", routes: ["col-du-vent", "high-passes"], minutes: 75 },
  { name: "Westgate Points Race", routes: ["outer-dyke", "newland-ring"], minutes: 75 },
  { name: "Isle Hill Classic", routes: ["isle-circuit"], minutes: 0, finish: "summit" },
  { name: "Heuvelland Classic", routes: ["heuvelland-classic", "bergrade-loop"], minutes: 80 },
];
const SUMMIT_RACE: Series = {
  name: "Summit Showdown",
  routes: ["alpe-dhuez", "ventoux-bedoin", "stelvio-prato", "koppenberg", "col-du-vent", "the-long-road"],
  minutes: 0,
  finish: "summit",
};
const SUMMIT_HOURS = [11, 20];
const LONG_RACE: Series = { name: "Tour of Aeolia", routes: ["island-tour", "tour-of-aeolia", "grand-tour"], minutes: 120 };
const GROUP_RIDES: Series[] = [
  { name: "Social Spin", routes: ["polder-ring", "dyke-and-saltpans", "harbour-loop", "newland-ring"], minutes: 45, band: [1.5, 2.0] },
  { name: "Endurance Club", routes: ["two-bays", "mills-and-marsh", "valley-circuit", "isle-circuit", "old-isle"], minutes: 75, band: [2.0, 2.5] },
  { name: "Coastal Coffee Ride", routes: ["cliffs-and-vines", "lighthouse-loop", "north-coast", "tern-isle"], minutes: 60, band: [1.8, 2.3] },
  { name: "Tempo Train", routes: ["windmill-run", "polder-loop", "saltpans-and-sluices", "outer-dyke"], minutes: 50, band: [2.8, 3.3] },
  {
    name: "Climbers' Club",
    routes: ["beech-hills", "pinewood-gravel", "ventoux-bedoin", "alpe-dhuez", "gull-head"],
    minutes: 70,
    band: [2.3, 2.8],
  },
];
/** The weekend's long ride, at 09:00 on Saturday and Sunday: once round the Grand Tour at endurance pace. */
const WEEKEND_RIDE: Series = { name: "Grand Tour Weekender", routes: ["grand-tour"], minutes: 180, band: [2.0, 2.5] };
const WEEKEND_RIDE_HOUR = 9;
const WORKOUT_ROUTES = [
  "polder-ring",
  "polder-loop",
  "windmill-run",
  "mills-and-marsh",
  "dyke-and-saltpans",
  "newland-ring",
  "outer-dyke",
];
const WORKOUT_CATEGORIES: WorkoutCategory[] = ["endurance", "sweetSpot", "threshold", "vo2max", "tempo", "recovery"];
const FIELD_SIZES: Record<RideEventKind, [number, number]> = { groupRide: [15, 40], race: [18, 40], groupWorkout: [12, 35] };
/** Laps are fitted at a reference rider's pace: 75 kg at 3 W/kg, the middle of category C. */
const REFERENCE_WATTS = 225.0;
/** Pacers' and group ride leaders' weight (the ride engine's `partner::KG`). */
export const PACER_KG = 72.0;

/** SplitMix64, as ZephyrKit's SeededRandom. */
export class SeededRandom {
  private state: bigint;
  constructor(seed: bigint) {
    this.state = u64.from(seed);
  }
  next(): bigint {
    this.state = u64.add(this.state, 0x9e3779b97f4a7c15n);
    let z = this.state;
    z = u64.mul(z ^ (z >> 30n), 0xbf58476d1ce4e5b9n);
    z = u64.mul(z ^ (z >> 27n), 0x94d049bb133111ebn);
    return z ^ (z >> 31n);
  }
  /** `next(upperBound:)`: Lemire's multiply-and-reject, as the standard library draws it. */
  nextBelow(upperBound: bigint): bigint {
    let random = this.next();
    let m = random * upperBound;
    const low = (x: bigint) => x & 0xffffffffffffffffn;
    if (low(m) < upperBound) {
      const t = u64.sub(0n, upperBound) % upperBound;
      while (low(m) < t) {
        random = this.next();
        m = random * upperBound;
      }
    }
    return m >> 64n;
  }
  /** `Int.random(in: low...high, using:)`. */
  closed(low: number, high: number): number {
    return low + Number(this.nextBelow(BigInt(high - low) + 1n));
  }
  /** `Int.random(in: 0..<count, using:)`. */
  below(count: number): number {
    return Number(this.nextBelow(BigInt(count)));
  }
  /** `Double.random(in: low...high, using:)`. */
  doubleClosed(low: number, high: number): number {
    const max = 1n << 53n;
    const r = this.nextBelow(max + 1n);
    if (r === max) return high;
    return (high - low) * (Number(r) * (Number.EPSILON / 2)) + low;
  }
  /** `Double.random(in: low..<high, using:)`: Swift masks the low 53 bits rather than drawing below a bound. */
  doubleHalfOpen(low: number, high: number): number {
    for (;;) {
      const r = this.next() & ((1n << 53n) - 1n);
      const v = (high - low) * (Number(r) * (Number.EPSILON / 2)) + low;
      if (v !== high) return v;
    }
  }
  /** `randomElement(using:)`. */
  pick<T>(items: readonly T[]): T | undefined {
    return items.length === 0 ? undefined : items[this.below(items.length)];
  }
}

const REFERENCE_DATE_MS = Date.UTC(2001, 0, 1);

/** Whole laps of the route closest to `minutes` at a steady `watts`, at least one. */
export function lapsFor(world: World, routeID: string, minutes: number, watts: number, kg = 75): number {
  const route = worldRoute(world, routeID);
  if (!route) return 1;
  const lap = estimatedSeconds(ridePhysics(kg), route, watts);
  return Math.max(1, int(round((minutes * 60) / Math.max(lap, 1))));
}

export function hourOfDay(ctx: EngineContext, instant: string): number {
  return ctx.cal.hour(instant) + ctx.cal.minute(instant) / 60;
}

const pad2 = (n: number) => String(n).padStart(2, "0");

function layOut(ctx: EngineContext, world: World, day: string): RideEvent[] {
  const midnight = ctx.cal.startOfDay(day);
  const days = int((toMs(midnight) - REFERENCE_DATE_MS) / 1000 / 86400);
  const random = new SeededRandom(u64.mul(u64.from(days), 0x9e3779b97f4a7c15n) ^ 0xe7e5n);
  const events: RideEvent[] = [];
  let workoutTurn = days % WORKOUT_CATEGORIES.length;
  const dayString = ctx.cal.day(midnight);
  const weekend = ctx.cal.weekday(midnight) >= 6;
  for (let slot = 0; slot < SLOTS; slot++) {
    const minute = FIRST_HOUR * 60 + slot * SLOT_MINUTES;
    // `date(byAdding: .minute)` is absolute time, so a DST day's starts shift by its hour.
    const start = addSeconds(midnight, minute * 60);
    const kind = KINDS[slot % KINDS.length]!;
    const id = `${dayString}-${pad2(FIRST_HOUR + Math.trunc(slot / 2))}${pad2((slot % 2) * 30)}`;
    const [low, high] = FIELD_SIZES[kind];
    const field = random.closed(low, high);
    if (kind === "race") {
      const series =
        minute === 12 * 60 + 30 ? LONG_RACE : SUMMIT_HOURS.some((h) => h * 60 === minute) ? SUMMIT_RACE : RACES[random.below(RACES.length)]!;
      const route = series.routes[random.below(series.routes.length)]!;
      const laps = series.finish === "summit" ? 1 : lapsFor(world, route, series.minutes, REFERENCE_WATTS * 1.05);
      const event: RideEvent = { id, kind, name: series.name, start, routeID: route, laps, fieldSize: field };
      if (series.finish !== undefined) event.finish = series.finish;
      events.push(event);
    } else if (kind === "groupRide") {
      const series =
        weekend && minute === WEEKEND_RIDE_HOUR * 60 ? WEEKEND_RIDE : GROUP_RIDES[random.below(GROUP_RIDES.length)]!;
      const route = series.routes[random.below(series.routes.length)]!;
      const mid = series.band ? (series.band[0] + series.band[1]) / 2 : 2;
      events.push({
        id,
        kind,
        name: series.name,
        start,
        routeID: route,
        laps: lapsFor(world, route, series.minutes, mid * PACER_KG, PACER_KG),
        band: series.band!,
        fieldSize: field,
      });
    } else {
      const category = WORKOUT_CATEGORIES[workoutTurn % WORKOUT_CATEGORIES.length]!;
      workoutTurn += 1;
      const pick = ctx.lib.templates(category).filter((t) => {
        const m = durationMinutes(t, "indoor");
        return m >= 40 && m <= 75;
      });
      if (pick.length === 0) continue;
      const template = pick[random.below(pick.length)]!;
      const route = WORKOUT_ROUTES[random.below(WORKOUT_ROUTES.length)]!;
      events.push({
        id,
        kind,
        name: template.name,
        start,
        routeID: route,
        laps: lapsFor(world, route, durationMinutes(template, "indoor"), REFERENCE_WATTS * 0.75),
        workoutID: template.id,
        fieldSize: field,
      });
    }
  }
  return events;
}

export interface PlannedRide {
  session: PlannedSession;
  template: WorkoutTemplate;
}

/**
 * The group workouts of the planned session's category ride the session itself; when its category isn't on the
 * rotation, the group workouts nearest 12:30 and 18:30 do.
 */
function ridePlanned(ctx: EngineContext, world: World, planned: PlannedRide, events: RideEvent[]): void {
  if (planned.template.test !== undefined) return;
  const workouts = events.map((e, k) => (e.kind === "groupWorkout" ? k : -1)).filter((k) => k >= 0);
  let chosen = workouts.filter((k) => ctx.lib.template(events[k]!.workoutID ?? "")?.category === planned.template.category);
  if (chosen.length === 0) {
    chosen = [];
    for (const hour of [12.5, 18.5]) {
      let best: number | undefined;
      for (const k of workouts) {
        if (best === undefined || Math.abs(hourOfDay(ctx, events[k]!.start) - hour) < Math.abs(hourOfDay(ctx, events[best]!.start) - hour)) {
          best = k;
        }
      }
      if (best !== undefined) chosen.push(best);
    }
  }
  for (const k of new Set(chosen)) {
    const event = events[k]!;
    events[k] = {
      id: event.id,
      kind: "groupWorkout",
      name: planned.template.name,
      start: event.start,
      routeID: event.routeID,
      laps: lapsFor(world, event.routeID, durationMinutes(planned.template, "indoor"), REFERENCE_WATTS * 0.75),
      workoutID: planned.template.id,
      fieldSize: event.fieldSize,
      sessionID: planned.session.id,
    };
  }
}

/** Every event on `day`'s date, in start order; `planned` is the day's planned ride, whose category's group workouts ride it. */
export function eventsOn(ctx: EngineContext, world: World, day: string, planned?: PlannedRide): RideEvent[] {
  const events = layOut(ctx, world, day);
  if (planned) ridePlanned(ctx, world, planned, events);
  return events;
}
