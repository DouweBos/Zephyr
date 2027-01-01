// The Swift calendar frozen before it was deleted (ZephyrKit's EventSchedule, EventLoad and EventPlanner on the real
// routes and catalog): the backend's calendar must lay out, fit and offer every case the same.
import { describe, expect, it } from "vitest";
import { fromMs, TrainingCalendar } from "../src/core/calendar";
import { counterIds, type EngineContext } from "../src/core/context";
import type { PlannedSession } from "../src/core/models";
import { aeolia, bundledLibrary, eventDay, eventLoadTSS, fitEvent, GROUP_RIDE_INTENSITY_BAND, intensityFactor, publicEventDay, worldRoute } from "../src/index";
import { bridged, expectParity, goldenContext, loadGolden } from "./support/golden";

const REFERENCE_DATE_S = 978_307_200;
const instant = (referenceSeconds: number) => fromMs((referenceSeconds + REFERENCE_DATE_S) * 1000);
const referenceSeconds = (instant: string) => Date.parse(instant) / 1000 - REFERENCE_DATE_S;

interface SessionFacts {
  id: string;
  isRide: boolean;
  planned: boolean;
  plannedTSS: number;
  isKey: boolean;
  workoutID?: string;
  variant?: "indoor" | "outdoor";
}

const session = (s: SessionFacts, date: string): PlannedSession => ({
  id: s.id,
  date,
  kind: s.isRide ? { ride: { templateID: s.workoutID!, variant: s.variant ?? "indoor" } } : { strength: { templateID: "strength" } },
  plannedTSS: s.plannedTSS,
  durationMinutes: 0,
  status: s.planned ? "planned" : "completed",
  isKey: s.isKey,
});

describe("events calendar parity", () => {
  it("theCalendarMatchesTheFrozenSwiftDays", () => {
    const file = { ...loadGolden("events/calendar"), timeZone: "Europe/Amsterdam" };
    const ctx = goldenContext(file);
    for (const c of file.cases) {
      const { midnight, now, ftp, kg, limit } = c.input;
      const day = instant(midnight);
      const sessions = (c.input.sessions as SessionFacts[]).map((s) => session(s, day));
      const tomorrow = (c.input.tomorrow as SessionFacts[]).map((s) => session(s, instant(midnight + 86_400)));
      const planned = c.input.planned
        ? { session: sessions.find((s) => s.id === c.input.planned.sessionID)!, template: ctx.lib.template(c.input.planned.workoutID)! }
        : undefined;
      const answer = eventDay(ctx, bridged, { day, now: instant(now), planned, sessions, tomorrow, ftp, kg, limit });
      expectParity(
        {
          ...answer,
          events: answer.events.map(({ penOpens: _, closes: __, field: ___, ...e }) => ({ ...e, start: referenceSeconds(e.start) })),
        },
        c,
      );
    }
  });
});

const cal = new TrainingCalendar("Europe/Amsterdam");
const ctx: EngineContext = { lib: bundledLibrary(), cal, now: "2026-12-28T00:00:00Z", newId: counterIds() };
/** Monday 2026-12-28 at local midnight, and the days after it. */
const day = (offset: number) => cal.addDays(cal.dayStart("2026-12-28"), offset);
const hours = (instant: string, midnight: string) => (Date.parse(instant) - Date.parse(midnight)) / 3_600_000;

describe("the server's calendar", () => {
  it("theWeekenderRidesWeekendMorningsAndStandsInForTheLongRide", () => {
    for (let offset = 0; offset < 7; offset++) {
      const rides = publicEventDay(ctx, aeolia, day(offset)).filter((e) => e.name === "Grand Tour Weekender");
      if (offset < 5) {
        expect(rides).toEqual([]);
        continue;
      }
      expect(rides).toHaveLength(1);
      const ride = rides[0]!;
      expect([hours(ride.start, day(offset)), ride.routeID, ride.laps, ride.leaderWattsPerKg]).toEqual([9, "grand-tour", 1, 2.3]);
      const end = ctx.lib.template("end-180")!;
      const long = session({ id: "long", isRide: true, planned: true, plannedTSS: 0, isKey: false, workoutID: end.id }, day(offset));
      const first = fitEvent(ctx, aeolia, ride, [long], [], 250, 72);
      expect(first.load!.minutes).toBeGreaterThan(150);
      expect(first.load!.minutes).toBeLessThan(210);
      expect(Math.abs(first.load!.intensityFactor - intensityFactor(end, "indoor"))).toBeLessThanOrEqual(GROUP_RIDE_INTENSITY_BAND);
      const sized = { ...long, plannedTSS: eventLoadTSS(first.load!) };
      const fit = fitEvent(ctx, aeolia, ride, [sized], [], 250, 72);
      expect(fit.verdict.kind).toBe("standsIn");
      expect(fit.warnings.some((w) => w.kind === "hardOnEasyDay")).toBe(false);
    }
  });

  it("pensOpenTenMinutesAheadAndOnlyRidesTakeLateRiders", () => {
    for (const e of publicEventDay(ctx, aeolia, day(3))) {
      expect(hours(e.penOpens, e.start)).toBeCloseTo(-10 / 60, 9);
      expect(hours(e.closes, e.start)).toBeCloseTo(e.kind === "race" ? 0 : 10 / 60, 9);
    }
  });

  it("fourWeeksCarryTheWestsRacesRidesAndWorkouts", () => {
    const events = Array.from({ length: 28 }, (_, k) => publicEventDay(ctx, aeolia, day(k))).flat();
    const points = events.filter((e) => e.name === "Westgate Points Race");
    expect(points.length).toBeGreaterThan(0);
    expect(points.every((e) => e.laps === 2 && worldRoute(aeolia, e.routeID)!.segments.some((s) => s.id.startsWith("westgate-sprint")))).toBe(true);
    const classic = events.filter((e) => e.name === "Isle Hill Classic");
    const top = worldRoute(aeolia, "isle-circuit")!.segments.find((s) => s.id === "isle-hill")!.endM;
    expect(classic.length).toBeGreaterThan(0);
    expect(classic.every((e) => e.isSummitFinish && e.routeID === "isle-circuit" && e.laps === 1 && e.distanceM === top)).toBe(true);
    const used = new Set(events.map((e) => e.routeID));
    for (const id of ["newland-ring", "outer-dyke", "old-isle", "isle-circuit", "grand-tour", "gull-head", "tern-isle"]) expect(used).toContain(id);
    const workouts = events.filter((e) => e.kind === "groupWorkout");
    expect(workouts.some((e) => e.routeID === "newland-ring") && workouts.some((e) => e.routeID === "outer-dyke")).toBe(true);
    expect(workouts.every((e) => worldRoute(aeolia, e.routeID)!.style === "flats")).toBe(true);
  });
});
