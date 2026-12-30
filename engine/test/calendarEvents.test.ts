// Plan in your calendar's events: done sessions, notes and timed blocks (ported from the app's CalendarEventTests).
import { describe, expect, it } from "vitest";
import { type Activity, calendarEvents, type PlannedSession, type TrainingPlan } from "../src/index";
import { activity, cal, ctxAt, day, monday } from "./support/planning";

const c = ctxAt(monday);
const threshold = c.lib.templates("threshold")[0]!;
const strengthTemplate = c.lib.strengthSessions[0]!;

const ride = (offset: number, extra: Partial<PlannedSession> = {}): PlannedSession => ({
  id: `ride-${offset}`,
  date: day(offset),
  kind: { ride: { templateID: threshold.id, variant: "indoor" } },
  plannedTSS: 80,
  durationMinutes: 75,
  status: "planned",
  isKey: true,
  ...extra,
});

const strength = (offset: number): PlannedSession => ({
  id: `strength-${offset}`,
  date: day(offset),
  kind: { strength: { templateID: strengthTemplate.id } },
  plannedTSS: 30,
  durationMinutes: 40,
  status: "planned",
  isKey: false,
});

const plan = (sessions: PlannedSession[]): TrainingPlan => ({
  id: "p",
  anchor: monday,
  updatedAt: monday,
  weeks: [{ start: monday, phase: "base", cycle: 1, weekInCycle: 1, targetTSS: 300, sessions }],
});

describe("calendar events", () => {
  it("says a finished session is done, with the ride's numbers, and keeps its notes", () => {
    const a: Activity = activity("a1", monday, 3_735, { distanceM: 31_400, avgPower: 215, normalizedPower: 232, avgHeartRate: 142, tss: 78 });
    const events = calendarEvents(c, plan([ride(0, { status: "completed", activityID: "a1" }), ride(2)]), 250, "home", undefined, [a]);
    const done = events.find((e) => e.sessionId === "ride-0")!;
    expect(done.title).toBe(`Done: ${threshold.name}`);
    expect(done.notes.split("\n")[0]).toBe("Done: 1:02:15 · 78 TSS · 215 W avg · 232 W NP · 142 bpm avg · 31.4 km");
    expect(done.notes).toContain("75 min · 80 TSS · Indoor");
    expect(done.minutes).toBe(62);
    expect(events.find((e) => e.sessionId === "ride-2")!.title).toBe(threshold.name);
    expect(done.notes).toContain("Planned by Zephyr");
  });

  it("lists a strength session's exercises for the rider's equipment", () => {
    const [event] = calendarEvents(c, plan([strength(1)]), 250, "home", undefined, []);
    expect(event!.notes).toContain(`Strength · `);
    expect(event!.notes).toContain("Exercises:\n• ");
  });

  it("makes timed blocks one after another on a day with a training time, rides first", () => {
    const events = calendarEvents(c, plan([strength(1), ride(1), ride(2)]), 250, "home", { "2": 18 * 60 + 30 }, []);
    expect(events.map((e) => e.sessionId)).toEqual(["ride-1", "strength-1", "ride-2"]);
    const [rideBlock, strengthBlock, wednesday] = events;
    expect(rideBlock!.start).toBe(cal.setTime(day(1), 18, 30));
    expect(strengthBlock!.start).toBe(cal.addHours(rideBlock!.start!, 75 / 60));
    expect(wednesday!.start).toBeNull();
    expect(rideBlock!.day).toBe(cal.day(day(1)));
  });

  it("leaves out skipped sessions and days gone by", () => {
    const events = calendarEvents(ctxAt(day(1)), plan([ride(0), ride(2, { status: "skipped" }), ride(3)]), 250, "home", undefined, []);
    expect(events.map((e) => e.sessionId)).toEqual(["ride-3"]);
  });
});
