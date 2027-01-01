// Which strength session the planner picks (spec/engine/week-planner.md, Strength selection).
import { describe, expect, it } from "vitest";
import {
  chooseStrength,
  isLegHeavy,
  planWeek,
  strengthMinutes,
  strengthTemplates,
  templateIdOf,
  type CyclePosition,
  type StrengthSessionTemplate,
  type TrainingWeek,
} from "../src/index";
import { ctxAt, profile } from "./support/rules";

const ctx = ctxAt();
const monday = "2026-01-04T23:00:00Z";
const position = (cycle: number, weekInCycle: number): CyclePosition => ({
  cycle,
  weekInCycle,
  phase: weekInCycle === 4 ? "recovery" : cycle % 3 === 0 ? "build" : "base",
});
const strengthOf = (week: TrainingWeek): StrengthSessionTemplate[] =>
  week.sessions.map((s) => ctx.lib.strengthSession(templateIdOf(s.kind))).filter((s) => s !== undefined);

describe("strength selection", () => {
  it("rotatesWholeBodySessionsSoNoWeekRepeatsTheLast", () => {
    const rider = profile({ strengthPerWeek: 1 });
    let last: string | undefined;
    for (const weekInCycle of [1, 2, 3]) {
      const [session] = strengthOf(planWeek(ctx, monday, position(1, weekInCycle), 420, rider));
      expect(session?.focus).toBe("wholeBody");
      expect(session?.id).not.toBe(last);
      last = session?.id;
    }
    const twice = strengthOf(planWeek(ctx, monday, position(1, 1), 420, profile({ strengthPerWeek: 2 })));
    expect(new Set(twice.map((s) => s.id)).size).toBe(twice.length);
  });

  it("choosesByPhaseAndNoviceStatus", () => {
    const base = strengthTemplates(ctx, position(1, 1), profile());
    expect(base.every((s) => s.phase === "foundation" && s.focus === "wholeBody" && !s.novice)).toBe(true);
    expect(base.length).toBeGreaterThanOrEqual(3);
    const build = strengthTemplates(ctx, { cycle: 3, weekInCycle: 1, phase: "build" }, profile());
    expect(build.every((s) => s.phase === "maintenance" && s.focus === "wholeBody")).toBe(true);
    expect(build.every((s) => strengthMinutes(s) > 25)).toBe(true);
    const recovery = strengthTemplates(ctx, position(1, 4), profile());
    expect(recovery.every((s) => s.phase === "mobility")).toBe(true);
    const novice = strengthTemplates(ctx, position(1, 1), profile({ focus: "gettingStarted" }));
    expect(novice.every((s) => s.novice)).toBe(true);
  });

  it("writesBodyweightSessionsForRidersWithNoEquipment", () => {
    const none = strengthTemplates(ctx, position(1, 1), profile({ equipment: "none" }));
    expect(none.length).toBeGreaterThanOrEqual(2);
    expect(none.every((s) => s.equipment?.includes("none"))).toBe(true);
    const gym = strengthTemplates(ctx, position(1, 1), profile({ equipment: "gym" }));
    expect(gym.every((s) => s.equipment === undefined)).toBe(true);
  });

  it("fitsTheDaysTimeWithAnExpressSession", () => {
    const pool = strengthTemplates(ctx, position(1, 1), profile());
    const pick = chooseStrength(ctx, pool, profile(), 0, 22, false)!;
    expect(strengthMinutes(pick)).toBeLessThanOrEqual(22);
    expect(pick.focus).toBe("wholeBody");
    expect(strengthMinutes(chooseStrength(ctx, pool, profile(), 0, 90, false)!)).toBeGreaterThan(25);
  });

  it("keepsTheLegsLightTheDayBeforeTheLongRide", () => {
    const pool = strengthTemplates(ctx, position(1, 1), profile());
    expect(pool.every((s) => isLegHeavy(ctx.lib, s))).toBe(true);
    for (let turn = 0; turn < 4; turn++) {
      const pick = chooseStrength(ctx, pool, profile(), turn, 60, true)!;
      expect(isLegHeavy(ctx.lib, pick), pick.id).toBe(false);
    }
    // In a planned week: whatever lands the day before the long ride is light on the legs.
    const rider = profile({ availability: { "1": 0, "2": 60, "3": 0, "4": 60, "5": 60, "6": 240, "7": 0 } });
    for (const weekInCycle of [1, 2, 3]) {
      const week = planWeek(ctx, monday, position(1, weekInCycle), 420, rider);
      const long = week.sessions.reduce((a, b) => (a.durationMinutes >= b.durationMinutes ? a : b));
      const before = ctx.cal.addDays(long.date, -1);
      for (const s of week.sessions.filter((s) => s.date === before)) {
        const template = ctx.lib.strengthSession(templateIdOf(s.kind));
        if (template) expect(isLegHeavy(ctx.lib, template), template.id).toBe(false);
      }
    }
  });
});
