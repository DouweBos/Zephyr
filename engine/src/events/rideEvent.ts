// One event on Zephyr Ride's calendar and how it went, as the plan and progress read them (RideEvent.swift,
// EventResult.swift). Riding it, with the field, stays Swift.
import { type Instant, secondsBetween } from "../core/calendar";
import { round } from "../core/swift";
import { type World, worldRoute, type WorldRoute } from "./world";

export type RideEventKind = "groupRide" | "groupWorkout" | "race";
export const RIDE_EVENT_KINDS: readonly RideEventKind[] = ["groupRide", "groupWorkout", "race"];
export type RaceFinish = "line" | "summit";

export interface RideEvent {
  id: string;
  kind: RideEventKind;
  name: string;
  start: Instant;
  routeID: string;
  laps: number;
  /** The group ride leader's W/kg band, `[low, high]`; they ride its middle. */
  band?: [number, number];
  workoutID?: string;
  /** Bots signed up, not counting you. */
  fieldSize: number;
  /** A group workout riding the rider's own planned session. */
  sessionID?: string;
  finish?: RaceFinish;
}

export const PEN_OPENS_S = 600.0;
export const LATE_JOIN_S = 600.0;

export const isSummitFinish = (e: RideEvent): boolean => e.kind === "race" && e.finish === "summit";

export function eventRoute(world: World, e: RideEvent): WorldRoute | undefined {
  return worldRoute(world, e.routeID);
}

/** To the line: every lap, or on a summit finish the laps before the last and the last up to the climb's top. */
export function eventDistanceM(world: World, e: RideEvent): number {
  const route = eventRoute(world, e);
  if (!route) return 0;
  if (!isSummitFinish(e) || route.summitM === undefined) return route.lengthM * e.laps;
  return route.lengthM * (e.laps - 1) + route.summitM;
}

/** The leader's pace: the band's middle, to a tenth. */
export function leaderWattsPerKg(e: RideEvent): number | undefined {
  return e.band ? round(((e.band[0] + e.band[1]) / 2) * 10) / 10 : undefined;
}

export type Availability =
  | { kind: "upcoming"; seconds: number }
  | { kind: "pen"; seconds: number }
  | { kind: "lateJoin"; seconds: number }
  | { kind: "closed" };

export function availability(e: RideEvent, now: Instant): Availability {
  const toStart = secondsBetween(now, e.start);
  if (toStart > PEN_OPENS_S) return { kind: "upcoming", seconds: toStart - PEN_OPENS_S };
  if (toStart > 0) return { kind: "pen", seconds: toStart };
  if (e.kind !== "race" && -toStart < LATE_JOIN_S) return { kind: "lateJoin", seconds: -toStart };
  return { kind: "closed" };
}

export function canJoin(e: RideEvent, now: Instant): boolean {
  const a = availability(e, now).kind;
  return a === "pen" || a === "lateJoin";
}

/** The events still to come or taking riders at `now`. */
export function upcomingEvents(events: readonly RideEvent[], now: Instant): RideEvent[] {
  return events.filter((e) => availability(e, now).kind !== "closed" || e.start > now);
}

// Race categories by FTP per kilo, as Zwift's category enforcement sets them for open events.

export type RaceCategory = "A" | "B" | "C" | "D";
const CATEGORY_FLOORS: [RaceCategory, number, number][] = [
  ["A", 4.2, 250],
  ["B", 3.36, 200],
  ["C", 2.63, 150],
];

export function raceCategory(ftp: number, kg: number): RaceCategory {
  const wkg = ftp / Math.max(kg, 1);
  return CATEGORY_FLOORS.find(([, w, watts]) => wkg >= w && ftp >= watts)?.[0] ?? "D";
}

// How an event went, saved on its activity.

export interface EventResultRow {
  place: number;
  name: string;
  category?: RaceCategory;
  seconds?: number;
  sprintPoints: number;
  komPoints: number;
  isYou: boolean;
}

export interface EventResult {
  eventID: string;
  kind: RideEventKind;
  name: string;
  place?: number;
  fieldSize: number;
  category?: RaceCategory;
  categoryPlace?: number;
  categorySize?: number;
  seconds?: number;
  gapSeconds?: number;
  sprintPoints: number;
  komPoints: number;
  rows: EventResultRow[];
  jerseys?: ("sprint" | "kom")[];
  rivals?: { name: string; place?: number; beaten: boolean }[];
  leftAfterSeconds?: number;
  stickyBottles?: number;
}

/** Your place overall, or in your category when it's better: a category win is a win. */
export function bestPlace(r: Pick<EventResult, "place" | "categoryPlace">): number | undefined {
  if (r.place === undefined) return undefined;
  return Math.min(r.place, r.categoryPlace ?? r.place);
}

export function ordinal(n: number): string {
  const m100 = n % 100;
  const suffix = m100 >= 11 && m100 <= 13 ? "th" : ["th", "st", "nd", "rd", "th", "th", "th", "th", "th", "th"][n % 10];
  return `${n}${suffix}`;
}

/** "3rd of 24". */
export function placeLine(r: EventResult): string | undefined {
  return r.place === undefined ? undefined : `${ordinal(r.place)} of ${r.fieldSize}`;
}
