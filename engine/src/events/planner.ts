// How an event sits with the day's plan (EventPlanner.swift): a group workout of the planned session, a stand-in for
// it, or an extra ride the replan will answer; and what Today and the route picker offer first.
import type { Instant } from "../core/calendar";
import type { EngineContext } from "../core/context";
import type { PlannedSession, WorkoutCategory } from "../core/models";
import { int, round } from "../core/swift";
import { inBand, LOAD_BAND } from "../library/compliance";
import { intensityFactor } from "../library/workout";
import { estimateEventLoad, type EventLoad, eventLoadTSS, eventNeedsRecovery } from "./load";
import { availability, type RideEvent } from "./rideEvent";
import { eventsOn, type PlannedRide } from "./schedule";
import type { World } from "./world";

export type EventVerdict =
  /** The field rides the planned session: it completes it like riding it alone. */
  | { kind: "ridesSession"; session: PlannedSession }
  /** Its load and intensity match the planned ride closely enough to count as it. */
  | { kind: "standsIn"; session: PlannedSession }
  /** Not the session: it counts as a ride all the same, and the replan answers it. */
  | { kind: "offPlan" };

export type EventWarning =
  | { kind: "hardOnEasyDay"; session: string }
  | { kind: "restDay" }
  | { kind: "loadOff"; session: string; share: number }
  | { kind: "tomorrowEases" };

export function warningMessage(w: EventWarning): string {
  switch (w.kind) {
    case "hardOnEasyDay":
      return `A race is a hard session and today is ${w.session}: the plan reads it as overdone.`;
    case "restDay":
      return "Today is a rest day: this counts as an extra ride.";
    case "loadOff":
      return `About ${int(round(w.share * 100))}% of ${w.session}'s load, so it can't stand in for it.`;
    case "tomorrowEases":
      return "Tomorrow's ride will ease after it, as after any hard ride.";
  }
}

export interface EventFit {
  event: RideEvent;
  load?: EventLoad;
  verdict: EventVerdict;
  warnings: EventWarning[];
}

/** The planned session the ride will complete, when it fits the plan. */
export const fitSession = (fit: EventFit): PlannedSession | undefined => (fit.verdict.kind === "offPlan" ? undefined : fit.verdict.session);

/** Races stand in for the hard work races are made of, at and above threshold with repeated surges. */
export const RACE_STANDS_FOR: ReadonlySet<WorkoutCategory> = new Set(["threshold", "vo2max", "anaerobic", "sprint"]);
/** A group ride stands in for a ride within this much intensity factor of it (convention: Zephyr). */
export const GROUP_RIDE_INTENSITY_BAND = 0.05;

const isPlannedRide = (s: PlannedSession) => "ride" in s.kind && s.status === "planned";

function fitted(event: RideEvent, load: EventLoad | undefined, verdict: EventVerdict, warnings: EventWarning[]): EventFit {
  const fit: EventFit = { event, verdict, warnings };
  if (load) fit.load = load;
  return fit;
}

/** How `event` fits `sessions` (the day's planned sessions) for a rider of `ftp` and `kg`; `tomorrow` is tomorrow's. */
export function fitEvent(
  ctx: EngineContext,
  world: World,
  event: RideEvent,
  sessions: readonly PlannedSession[],
  tomorrow: readonly PlannedSession[],
  ftp: number,
  kg: number,
): EventFit {
  const load = estimateEventLoad(ctx, world, event, ftp, kg);
  const ride = sessions.find(isPlannedRide);
  const template = ride && "ride" in ride.kind ? ctx.lib.template(ride.kind.ride.templateID) : undefined;
  const warnings: EventWarning[] = [];
  const eases = load !== undefined && eventNeedsRecovery(load) && tomorrow.some(isPlannedRide);
  if (!ride || !template || !("ride" in ride.kind)) {
    if (!sessions.some((s) => s.status === "planned")) warnings.push({ kind: "restDay" });
    if (eases) warnings.push({ kind: "tomorrowEases" });
    return fitted(event, load, { kind: "offPlan" }, warnings);
  }
  if (event.kind === "groupWorkout" && (event.sessionID === ride.id || event.workoutID === template.id)) {
    return fitted(event, load, { kind: "ridesSession", session: ride }, []);
  }
  const share = (load ? eventLoadTSS(load) : 0) / Math.max(ride.plannedTSS, 1);
  const within = inBand(LOAD_BAND, share);
  let standsIn = false;
  if (event.kind === "race") standsIn = within && RACE_STANDS_FOR.has(template.category);
  else if (event.kind === "groupRide") {
    standsIn =
      within && Math.abs((load?.intensityFactor ?? 0) - intensityFactor(template, ride.kind.ride.variant)) <= GROUP_RIDE_INTENSITY_BAND;
  }
  if (standsIn) return fitted(event, load, { kind: "standsIn", session: ride }, []);
  if (event.kind === "race" && !ride.isKey) warnings.push({ kind: "hardOnEasyDay", session: template.name });
  if (!within) warnings.push({ kind: "loadOff", session: template.name, share });
  if (eases || (event.kind === "race" && !ride.isKey && load !== undefined && eventNeedsRecovery(load))) {
    warnings.push({ kind: "tomorrowEases" });
  }
  return fitted(event, load, { kind: "offPlan" }, warnings);
}

/** The group workouts of today's session, then events that can stand in for it, each still open or yet to come. */
export function eventOffers(
  ctx: EngineContext,
  world: World,
  events: readonly RideEvent[],
  sessions: readonly PlannedSession[],
  tomorrow: readonly PlannedSession[],
  now: Instant,
  ftp: number,
  kg: number,
  limit = 3,
): EventFit[] {
  const fits = events
    .filter((e) => availability(e, now).kind !== "closed")
    .map((e) => fitEvent(ctx, world, e, sessions, tomorrow, ftp, kg));
  const session = fits.filter((f) => f.verdict.kind === "ridesSession");
  const standIns = fits.filter((f) => f.verdict.kind === "standsIn");
  return [...session, ...standIns].slice(0, limit);
}

/**
 * Today's offers as the apps work them out (AppSession+Events): the day's calendar with its planned ride riding the
 * group workouts of its category, fitted to today's and tomorrow's sessions. `planned` is today's planned ride.
 */
export function todaysEventOffers(
  ctx: EngineContext,
  world: World,
  args: {
    now: Instant;
    planned?: PlannedRide;
    sessions: readonly PlannedSession[];
    tomorrow: readonly PlannedSession[];
    ftp: number;
    kg: number;
    limit?: number;
  },
): EventFit[] {
  const events = eventsOn(ctx, world, args.now, args.planned);
  return eventOffers(ctx, world, events, args.sessions, args.tomorrow, args.now, args.ftp, args.kg, args.limit);
}
