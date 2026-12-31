// The ride summary's report (spec/engine/training-summary.md, Ride report).
import { describe, expect, it } from "vitest";
import { type PlannedSession, rideReport, type TrainingPlan, type TrainingWeek } from "../src/index";
import { cal, ctxAt, ride } from "./support/rules";

const monday = cal.startOfWeek("2026-03-11T12:00:00Z");
const day = (offset: number, hour = 9) => cal.addDays(monday, offset).replace("T00:00:00", `T${String(hour).padStart(2, "0")}:00:00`);

function session(id: string, offset: number, tss: number, minutes: number): PlannedSession {
  return { id, date: cal.addDays(monday, offset), kind: { ride: { templateID: "end-60", variant: "indoor" } }, plannedTSS: tss, durationMinutes: minutes, status: "planned", isKey: false };
}

function week(offset: number, sessions: PlannedSession[]): TrainingWeek {
  return { start: cal.addDays(monday, 7 * offset), phase: "base", cycle: 1, weekInCycle: 1, targetTSS: 300, sessions };
}

/** 300 TSS and 300 minutes a week, three weeks back to this one. */
const plan: TrainingPlan = {
  id: "plan",
  anchor: cal.addDays(monday, -21),
  updatedAt: monday,
  weeks: [-3, -2, -1, 0].map((w) => week(w, [session(`a${w}`, 7 * w + 1, 150, 150), session(`b${w}`, 7 * w + 3, 150, 150)])),
};

const done = (id: string, offset: number, tss: number, extra = {}) => ride(id, cal.addDays(monday, offset), { tss, durationSec: 3600, ...extra });

describe("rideReport", () => {
  it("countsThisWeekWithTheRideAndTheStreakOnceItReachesThreeQuarters", () => {
    const ctx = ctxAt(cal.addDays(monday, 3));
    // Two weeks on plan (240 and 300 of 300), the one before short (100).
    const history = [done("w3", -20, 100), done("w2", -13, 240), done("w1a", -6, 150), done("w1b", -5, 150), done("mon", 1, 120)];
    const today = done("today", 3, 110, { movingSec: 3000 });
    const report = rideReport(ctx, plan, history, today, 7);
    expect(report.week).toMatchObject({ plannedTSS: 300, doneTSS: 230, plannedMinutes: 300, doneMinutes: 110, rideTSS: 110, rideMinutes: 50 });
    expect(report.streak).toMatchObject({ weeks: 3, thisWeekCounts: true });
    const easy = rideReport(ctx, plan, history, { ...today, tss: 40 }, 7);
    expect(easy.streak).toMatchObject({ weeks: 2, thisWeekCounts: false });
  });

  it("countsASavedRideOnce", () => {
    const ctx = ctxAt(cal.addDays(monday, 3));
    const today = done("today", 3, 110);
    expect(rideReport(ctx, plan, [today], today, 7)).toEqual(rideReport(ctx, plan, [], today, 7));
  });

  it("movesFitnessAndFatigueTodayAndFormTomorrow", () => {
    const ctx = ctxAt(cal.addDays(monday, 3));
    const history = Array.from({ length: 120 }, (_, i) => done(`d${i}`, i - 117, 40));
    const hard = done("hard", 3, 150);
    const { before, after } = rideReport(ctx, plan, history, hard, 7).form;
    expect(after.fitness - before.fitness).toBeCloseTo(150 / 42, 5);
    expect(after.fatigue - before.fatigue).toBeCloseTo(150 / 7, 5);
    expect(after.form).toBeCloseTo(after.fitness - after.fatigue, 9);
    expect(before.state).toBe("neutral");
    expect(after.state).toBe("productive");
  });

  it("comparesTheRidesBestsWithTheLastNinetyDays", () => {
    const ctx = ctxAt(cal.addDays(monday, 3));
    const old = done("old", -120, 50, { meanMax: { "5": 900, "60": 500 } });
    const recent = done("recent", -10, 50, { meanMax: { "5": 700, "60": 400, "300": 300 } });
    const today = done("today", 3, 60, { meanMax: { "5": 720, "60": 380, "300": 310, "1200": 250 } });
    const report = rideReport(ctx, plan, [old, recent], today, 7);
    expect(report.bests.windowDays).toBe(90);
    expect(report.bests.durations).toEqual([
      { seconds: 5, ride: 720, best: 700 },
      { seconds: 60, ride: 380, best: 400 },
      { seconds: 300, ride: 310, best: 300 },
      { seconds: 1200, ride: 250 },
    ]);
  });

  it("hasNoWeekWithoutAPlan", () => {
    const ctx = ctxAt(cal.addDays(monday, 3));
    const report = rideReport(ctx, { ...plan, weeks: [] }, [], done("today", 3, 60), 7);
    expect(report.week).toBeUndefined();
    expect(report.streak.weeks).toBe(0);
  });
});
