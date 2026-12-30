// Zephyr Ride's calendar as the backend serves it: the day's events with what the apps show of each (route name,
// distance, pen), and for a signed-in rider how each fits their plan, what to offer first and their race category.
import { addSeconds, type Instant } from "../core/calendar";
import type { EngineContext } from "../core/context";
import type { PlannedSession } from "../core/models";
import { type EventLoad, eventIsHighIntensity, eventLoadTSS, eventNeedsRecovery } from "./load";
import { type EventFit, eventOffers, fitEvent, warningMessage } from "./planner";
import {
  eventDistanceM,
  eventRoute,
  isSummitFinish,
  LATE_JOIN_S,
  leaderWattsPerKg,
  PEN_OPENS_S,
  type RaceCategory,
  raceCategory,
  type RideEvent,
} from "./rideEvent";
import { eventsOn, type PlannedRide } from "./schedule";
import type { World } from "./world";
import { eventField, type FieldRider, fieldSeed } from "../world/field";

export interface CalendarEvent extends RideEvent {
  routeName: string;
  distanceM: number;
  isSummitFinish: boolean;
  leaderWattsPerKg?: number;
  /** When the pen opens, and when the event stops taking riders: a race at the gun, a ride or workout a while after. */
  penOpens: Instant;
  closes: Instant;
  /** Who's signed up besides you, `fieldSize` of the lobby's roster: the same for everyone. */
  field: FieldRider[];
}

export interface CalendarLoad extends EventLoad {
  tss: number;
  needsRecovery: boolean;
  isHighIntensity: boolean;
}

export interface CalendarFit {
  eventID: string;
  load?: CalendarLoad;
  verdict: { kind: "ridesSession" | "standsIn" | "offPlan"; sessionID?: string };
  warnings: { kind: string; session?: string; share?: number; message: string }[];
}

export interface EventDay {
  events: CalendarEvent[];
  fits: CalendarFit[];
  /** Event ids, best first: the planned session's group workouts, then stand-ins still open or to come. */
  offers: string[];
  category?: RaceCategory;
}

export function calendarEvent(world: World, e: RideEvent): CalendarEvent {
  const shown: CalendarEvent = {
    ...e,
    routeName: eventRoute(world, e)?.name ?? e.routeID,
    distanceM: eventDistanceM(world, e),
    isSummitFinish: isSummitFinish(e),
    penOpens: addSeconds(e.start, -PEN_OPENS_S),
    closes: e.kind === "race" ? e.start : addSeconds(e.start, LATE_JOIN_S),
    field: eventField(e, fieldSeed(e.start)),
  };
  const leader = leaderWattsPerKg(e);
  if (leader !== undefined) shown.leaderWattsPerKg = leader;
  return shown;
}

function calendarLoad(load: EventLoad): CalendarLoad {
  return { ...load, tss: eventLoadTSS(load), needsRecovery: eventNeedsRecovery(load), isHighIntensity: eventIsHighIntensity(load) };
}

export function calendarFit(fit: EventFit): CalendarFit {
  const out: CalendarFit = {
    eventID: fit.event.id,
    verdict: fit.verdict.kind === "offPlan" ? { kind: "offPlan" } : { kind: fit.verdict.kind, sessionID: fit.verdict.session.id },
    warnings: fit.warnings.map((w) => ({ ...w, message: warningMessage(w) })),
  };
  if (fit.load) out.load = calendarLoad(fit.load);
  return out;
}

/** The day's events as everyone sees them: the same calendar for every rider, signed in or not. */
export function publicEventDay(ctx: EngineContext, world: World, day: Instant): CalendarEvent[] {
  return eventsOn(ctx, world, day).map((e) => calendarEvent(world, e));
}

/**
 * The day's calendar for a rider: `planned` is the day's planned ride (its category's group workouts ride it),
 * `sessions` and `tomorrow` the plan's, `now` when offers are still open.
 */
export function eventDay(
  ctx: EngineContext,
  world: World,
  args: {
    day: Instant;
    now: Instant;
    planned?: PlannedRide;
    sessions: readonly PlannedSession[];
    tomorrow: readonly PlannedSession[];
    ftp: number;
    kg: number;
    limit?: number;
  },
): EventDay {
  const events = eventsOn(ctx, world, args.day, args.planned);
  const fits = events.map((e) => calendarFit(fitEvent(ctx, world, e, args.sessions, args.tomorrow, args.ftp, args.kg)));
  const offers = eventOffers(ctx, world, events, args.sessions, args.tomorrow, args.now, args.ftp, args.kg, args.limit);
  const day: EventDay = { events: events.map((e) => calendarEvent(world, e)), fits, offers: offers.map((f) => f.event.id) };
  if (args.ftp > 0) day.category = raceCategory(args.ftp, args.kg);
  return day;
}
