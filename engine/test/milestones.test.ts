// The block's next milestone and the plan choice at a first sync (spec/components/block-progress-card.md,
// spec/composites/account-sign-in.md), ported from BlockMilestoneTests.swift and PlanChoiceTests.swift.
import { describe, expect, it } from "vitest";
import {
  nextMilestone,
  type PlannedSession,
  planChoiceNeeded,
  planSummary,
  rideKind,
  type TrainingPhase,
  type TrainingPlan,
  type TrainingWeek,
} from "../src/index";
import { ctx, day, monday } from "./support/planning";

const week = (offset: number, phase: TrainingPhase, sessions: PlannedSession[] = []): TrainingWeek => ({
  start: day(7 * offset),
  phase,
  cycle: 1,
  weekInCycle: offset + 1,
  targetTSS: 400,
  sessions,
});
const test = (offset: number): PlannedSession => ({
  id: "test",
  date: day(offset),
  kind: rideKind("test-ftp20", "indoor"),
  plannedTSS: 70,
  durationMinutes: 60,
  status: "planned",
  isKey: true,
});
const plan = (weeks: TrainingWeek[], id = "plan"): TrainingPlan => ({ id, anchor: monday, weeks, updatedAt: ctx.now });

describe("block milestones", () => {
  it("theRecoveryWeekIsNamedWhenItComesFirst", () => {
    const next = nextMilestone(ctx, plan([week(0, "base"), week(1, "base"), week(2, "recovery", [test(17)])]), day(2))!;
    expect(next.kind).toBe("recoveryWeek");
    expect(next.date).toBe(day(14));
  });

  it("aTestBeforeTheRecoveryWeekIsNamedInstead", () => {
    const next = nextMilestone(ctx, plan([week(0, "base", [test(4)]), week(1, "recovery")]), day(1))!;
    expect(next.kind).toBe("test");
    expect(next.sessionID).toBe("test");
    expect(next.name).toBe(ctx.lib.template("test-ftp20")?.name);
  });

  it("inARecoveryWeekTheNextOneIsNamedAndDoneTestsDontCount", () => {
    const done = { ...test(1), status: "completed" as const };
    const next = nextMilestone(ctx, plan([week(0, "recovery", [done]), week(1, "base"), week(4, "recovery")]), day(2))!;
    expect(next.kind).toBe("recoveryWeek");
    expect(next.date).toBe(day(28));
    expect(nextMilestone(ctx, plan([week(0, "recovery")]), day(2))).toBeUndefined();
  });
});

describe("plan choice", () => {
  // The caller picks the account's newest live plan record; a deleted one is no plan.
  const withSessions = (n: number, id = "plan") =>
    plan(
      [
        {
          ...week(0, "base"),
          targetTSS: 300,
          sessions: Array.from({ length: n }, (_, d) => ({
            id: `s${d}`,
            date: day(d),
            kind: rideKind("endurance-90", "outdoor"),
            plannedTSS: 60,
            durationMinutes: 90,
            status: "planned" as const,
            isKey: false,
          })),
        },
      ],
      id,
    );

  it("aDifferentPlanInTheAccountIsAskedAbout", () => {
    const local = withSessions(4);
    expect(planChoiceNeeded(local, withSessions(2))).toBe(true);
    expect(planSummary(local)).toMatchObject({ sessions: 4, weeks: 1 });
  });

  it("nothingToAskWithoutTwoDifferentPlans", () => {
    const local = withSessions(3);
    expect(planChoiceNeeded(local, undefined)).toBe(false);
    expect(planChoiceNeeded(undefined, local)).toBe(false);
    expect(planChoiceNeeded(local, JSON.parse(JSON.stringify(local)))).toBe(false);
    expect(planChoiceNeeded(local, withSessions(0))).toBe(false);
    expect(planChoiceNeeded(withSessions(0), local)).toBe(false);
  });
});
