// Parity with ZephyrKit's rolling plan (Golden/PlanGeneratorGoldenTests.swift).
import { describe, it } from "vitest";
import {
  cyclePosition,
  extendPlan,
  planDayChanges,
  recentTemplates,
  regenerateCurrentWeek,
  replan,
  samplePlan,
  testWeek,
  type TrainingPlan,
  updatePlan,
  weekContaining,
} from "../src/index";
import { expectParity, goldenContext, loadGolden } from "./support/golden";

describe("plan generator parity", () => {
  it("extends plans from scratch and from an anchor", () => {
    const file = loadGolden("planning/extend");
    for (const c of file.cases) {
      const ctx = goldenContext(file);
      expectParity(extendPlan(ctx, c.input.plan ?? undefined, c.input.profile, c.input.fitness, c.input.today), c);
    }
  });

  it("rolls a plan forward over months", () => {
    const file = loadGolden("planning/rolling");
    for (const c of file.cases) {
      const ctx = goldenContext(file);
      let profile = c.input.profile;
      let plan: TrainingPlan | undefined;
      for (const step of c.input.steps) {
        if (step.profile) profile = step.profile;
        if (step.op === "regenerate" && plan) {
          plan = regenerateCurrentWeek(ctx, plan, profile, step.fitness, step.today);
        } else if (step.op === "replan") {
          plan = extendPlan(ctx, plan, profile, step.fitness, step.today);
          const week = weekContaining(ctx, plan, step.today);
          if (week) plan = updatePlan(ctx, plan, replan(ctx, week, [], step.today, profile, { tired: step.tired }).week);
        } else {
          plan = extendPlan(ctx, plan, profile, step.fitness, step.today);
        }
      }
      expectParity(plan, c);
    }
  });

  it("regenerates the current week and says which days changed", () => {
    const file = loadGolden("planning/regenerate");
    for (const c of file.cases) {
      const ctx = goldenContext(file);
      const i = c.input;
      const replanned = regenerateCurrentWeek(ctx, i.plan, i.profile, i.fitness, i.today);
      expectParity({ plan: replanned, changes: planDayChanges(ctx, i.plan, replanned, i.today, 28) }, c);
    }
  });

  it("plans a sample cycle for every focus and several hours", () => {
    const file = loadGolden("planning/samples");
    for (const c of file.cases) {
      const ctx = goldenContext(file);
      expectParity(samplePlan(ctx, c.input.focus, c.input.weeklyHours, c.input.start), c);
    }
  });

  it("schedules tests and remembers recent workouts", () => {
    const file = loadGolden("planning/tests");
    const ctx = goldenContext(file);
    for (const c of file.cases) {
      const i = c.input;
      if (c.name.startsWith("test-")) {
        const plan = { id: "plan", anchor: i.anchor, weeks: [], updatedAt: ctx.now };
        expectParity({ test: testWeek(ctx, cyclePosition(ctx, i.start, i.anchor), i.fitness, i.profile, plan, i.start) }, c);
      } else {
        expectParity(recentTemplates(ctx, i.start, i.plan), c);
      }
    }
  });
});
