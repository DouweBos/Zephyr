// Events' plan-side rules (spec/engine/events.md), ported from EventPlanTests.swift. The week comes from a hand-built
// plan rather than WeekPlanner (the planner's own port proves it); the replan rules live with the replanner's tests.
import { describe, expect, it } from "vitest";
import {
  aeolia,
  bundledLibrary,
  estimateEventLoad,
  eventLoadTSS,
  eventIsHighIntensity,
  eventNeedsRecovery,
  eventOffers,
  eventRoute,
  eventsOn,
  fitEvent,
  fitSession,
  hourOfDay,
  inBand,
  isSummitFinish,
  LOAD_BAND,
  type PlannedSession,
  RACE_STANDS_FOR,
  raceIntensity,
  RIDE_EVENT_KINDS,
  type RideEvent,
  SLOTS,
  tss,
  durationMinutes,
  type WorkoutTemplate,
} from "../src/index";
import { addSeconds, TrainingCalendar } from "../src/core/calendar";
import { counterIds, type EngineContext } from "../src/core/context";

const lib = bundledLibrary();
const cal = new TrainingCalendar("Europe/Amsterdam");
const ctx: EngineContext = { lib, cal, now: "2026-01-01T00:00:00Z", newId: counterIds() };
const monday = cal.startOfWeek("2025-12-29T09:20:00Z");

function ride(id: string, day: number, template: WorkoutTemplate, isKey: boolean): PlannedSession {
  return {
    id,
    date: cal.setTime(cal.addDays(monday, day), 18),
    kind: { ride: { templateID: template.id, variant: "indoor" } },
    plannedTSS: tss(template, "indoor"),
    durationMinutes: durationMinutes(template, "indoor"),
    status: "planned",
    isKey,
  };
}

/** A build week as the planner lays one out: easy days round quality ones. */
const week: PlannedSession[] = [
  ride("tue", 1, lib.template("vo2-5x4")!, true),
  ride("wed", 2, lib.templates("endurance")[0]!, false),
  ride("thu", 3, lib.templates("threshold")[0]!, true),
  ride("sat", 5, lib.templates("endurance")[1]!, false),
];

const event = (e: Partial<RideEvent> & Pick<RideEvent, "kind" | "routeID" | "laps">): RideEvent => ({
  id: "e",
  name: "Event",
  start: ctx.now,
  fieldSize: 30,
  ...e,
});

describe("events and the plan", () => {
  it("somethingStartsEveryHalfHourAllDay", () => {
    const events = eventsOn(ctx, aeolia, monday);
    expect(events.length).toBe(SLOTS);
    const starts = events.map((e) => hourOfDay(ctx, e.start));
    expect(starts[0] === 6 && starts[starts.length - 1] === 23.5).toBe(true);
    expect(starts.every((s, k) => k === 0 || s - starts[k - 1]! === 0.5)).toBe(true);
    for (const kind of RIDE_EVENT_KINDS) {
      const hours = events.filter((e) => e.kind === kind).map((e) => hourOfDay(ctx, e.start));
      expect(hours.every((h, k) => k === 0 || h - hours[k - 1]! <= 1.5)).toBe(true);
    }
    expect(events.every((e) => eventRoute(aeolia, e) !== undefined && e.laps >= 1 && e.fieldSize >= 12)).toBe(true);
    expect(events.filter((e) => e.kind === "groupRide").every((e) => e.band !== undefined)).toBe(true);
    expect(events.filter((e) => e.kind === "groupWorkout").every((e) => lib.template(e.workoutID ?? "") !== undefined)).toBe(true);
    expect(events.filter((e) => e.name === "Summit Showdown").map((e) => hourOfDay(ctx, e.start))).toEqual([11, 20]);
    const summits = events.filter(isSummitFinish);
    expect(summits.every((e) => eventRoute(aeolia, e)?.summitM !== undefined && e.laps === 1)).toBe(true);
    expect(eventsOn(ctx, aeolia, addSeconds(monday, 3600))).toEqual(events);
    const tomorrow = eventsOn(ctx, aeolia, cal.addDays(monday, 1));
    expect(tomorrow.map((e) => e.routeID)).not.toEqual(events.map((e) => e.routeID));
  });

  it("theGroupWorkoutsOfTodaysCategoryRideThePlannedSession", () => {
    const session = week.find((s) => s.isKey)!;
    const template = lib.template((session.kind as { ride: { templateID: string } }).ride.templateID)!;
    const mine = eventsOn(ctx, aeolia, session.date, { session, template }).filter((e) => e.sessionID === session.id);
    expect(mine.length).toBeGreaterThanOrEqual(2);
    expect(mine.every((e) => e.kind === "groupWorkout" && e.workoutID === template.id && e.name === template.name)).toBe(true);
  });

  it("raceIntensityFallsWithItsLength", () => {
    expect(raceIntensity(30)).toBe(1.05);
    expect(raceIntensity(60)).toBe(1.0);
    expect(raceIntensity(300)).toBe(0.88);
    expect(raceIntensity(120) > 0.92 && raceIntensity(120) < 0.96).toBe(true);
    const load = estimateEventLoad(ctx, aeolia, event({ kind: "race", routeID: "harbour-crit", laps: 3 }), 250, 72)!;
    expect(load.minutes > 15 && load.minutes < 45).toBe(true);
    expect(load.intensityFactor >= 1.0 && eventIsHighIntensity(load) && eventNeedsRecovery(load)).toBe(true);
    expect(Math.abs(eventLoadTSS(load) - (load.minutes / 60) * load.intensityFactor ** 2 * 100)).toBeLessThan(0.001);
    const long = estimateEventLoad(ctx, aeolia, event({ kind: "race", routeID: "tour-of-aeolia", laps: 1 }), 250, 72)!;
    expect(long.minutes > 90 && long.intensityFactor < load.intensityFactor && eventLoadTSS(long) > eventLoadTSS(load)).toBe(true);
  });

  it("aGroupRideCostsTheLeadersPaceAtYourWeight", () => {
    const load = estimateEventLoad(ctx, aeolia, event({ kind: "groupRide", routeID: "polder-ring", laps: 2, band: [1.5, 2.0] }), 250, 72)!;
    expect(Math.abs(load.intensityFactor - (1.8 * 72) / 250)).toBeLessThan(0.001);
    expect(eventNeedsRecovery(load)).toBe(false);
  });

  it("aRaceStandsInForAQualitySessionOfItsLoadButNotAnEasyRide", () => {
    const key = week.find((s) => {
      const id = "ride" in s.kind ? s.kind.ride.templateID : "";
      return s.isKey && RACE_STANDS_FOR.has(lib.template(id)?.category ?? "recovery");
    })!;
    let laps: number | undefined;
    for (let n = 1; n <= 12 && laps === undefined; n++) {
      const load = estimateEventLoad(ctx, aeolia, event({ kind: "race", routeID: "harbour-crit", laps: n }), 250, 71);
      if (inBand(LOAD_BAND, (load ? eventLoadTSS(load) : 0) / key.plannedTSS)) laps = n;
    }
    expect(laps).toBeDefined();
    const race = event({ kind: "race", routeID: "harbour-crit", laps: laps! });
    expect(fitEvent(ctx, aeolia, race, [key], [], 250, 71).verdict).toEqual({ kind: "standsIn", session: key });
    const easy = week.find((s) => !s.isKey)!;
    const onEasy = fitEvent(ctx, aeolia, race, [easy], [], 250, 71);
    expect(onEasy.verdict.kind).toBe("offPlan");
    expect(onEasy.warnings.some((w) => w.kind === "hardOnEasyDay")).toBe(true);
    expect(onEasy.warnings.some((w) => w.kind === "tomorrowEases")).toBe(true);
    expect(fitEvent(ctx, aeolia, race, [], [], 250, 71).warnings.some((w) => w.kind === "restDay")).toBe(true);
  });

  it("todaysGroupWorkoutIsOfferedFirst", () => {
    const session = week.find((s) => s.isKey)!;
    const template = lib.template((session.kind as { ride: { templateID: string } }).ride.templateID)!;
    const events = eventsOn(ctx, aeolia, session.date, { session, template });
    const morning = addSeconds(cal.startOfDay(session.date), 6 * 3600);
    const offers = eventOffers(ctx, aeolia, events, [session], [], morning, 250, 71);
    expect(offers[0]!.verdict).toEqual({ kind: "ridesSession", session });
    expect(offers[0]!.event.kind).toBe("groupWorkout");
    expect(offers.every((o) => fitSession(o)?.id === session.id)).toBe(true);
  });
});
