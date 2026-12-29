// Parity with ZephyrKit's periodization and week planner (Golden/PlanningGoldenTests.swift).
import { describe, it } from "vitest";
import {
  COMEBACK_STARTING_TSS_PER_HOUR,
  cyclePosition,
  defaultProfile,
  durabilityTemplate,
  keyCategories,
  keySessionCount,
  longRide,
  pick,
  planWeek,
  qualityMinutes,
  rampPoints,
  startingTSSPerHour,
  strengthCount,
  strengthTemplates,
  targetTSS,
  trainingStatus,
  WEEKLY_FITNESS_RESPONSE,
  type ComebackBreak,
  type TrainingFocus,
  type TrainingPhase,
} from "../src/index";
import { expectParity, goldenContext, loadGolden } from "./support/golden";

const FOCUSES: TrainingFocus[] = ["gettingStarted", "comeback", "allRound", "climbing", "sprint", "endurance"];
const PHASES: TrainingPhase[] = ["base", "build", "recovery"];

describe("planning parity", () => {
  it("places weeks in their cycle and sets their load", () => {
    const file = loadGolden("planning/periodization");
    const ctx = goldenContext(file);
    for (const c of file.cases) {
      if (c.name.startsWith("position-")) {
        expectParity(cyclePosition(ctx, c.input.weekStart, c.input.anchor), c);
      } else if (c.name.startsWith("target-")) {
        expectParity(targetTSS(c.input.position, c.input.fitness, c.input.profile), c);
      } else {
        const fitnesses: number[] = c.input.fitnesses;
        const counts: Record<string, number> = {};
        for (const phase of PHASES)
          for (const focus of FOCUSES)
            for (let cycle = 1; cycle <= 4; cycle++)
              for (let days = 0; days <= 7; days++) counts[`${phase}|${focus}|${cycle}|${days}`] = keySessionCount(phase, focus, cycle, days);
        const strength: Record<string, number> = {};
        for (const phase of PHASES)
          for (let perWeek = 0; perWeek <= 3; perWeek++)
            strength[`${phase}|${perWeek}`] = strengthCount(phase, defaultProfile(ctx, { strengthPerWeek: perWeek }));
        const categories: Record<string, string[]> = {};
        const starting: Record<string, number> = {};
        const quality: Record<string, number> = {};
        const statuses: Record<string, string> = {};
        for (const focus of FOCUSES) {
          for (const phase of PHASES) categories[`${focus}|${phase}`] = keyCategories(focus, phase);
          starting[focus] = startingTSSPerHour(focus);
          for (const gap of Object.keys(COMEBACK_STARTING_TSS_PER_HOUR) as ComebackBreak[]) {
            starting[`${focus}|${gap}`] = startingTSSPerHour(focus, gap);
          }
          quality[focus] = qualityMinutes(focus);
          fitnesses.forEach((f, i) => (statuses[`${focus}|${i}`] = trainingStatus(f, focus)));
        }
        expectParity(
          {
            keySessionCount: counts,
            strengthCount: strength,
            keyCategories: categories,
            startingTSSPerHour: starting,
            qualityMinutes: quality,
            rampPoints: fitnesses.map(rampPoints),
            trainingStatus: statuses,
            weeklyFitnessResponse: WEEKLY_FITNESS_RESPONSE,
          },
          c,
        );
      }
    }
  });

  it("plans whole weeks", () => {
    const file = loadGolden("planning/weeks");
    for (const c of file.cases) {
      const ctx = goldenContext(file);
      const i = c.input;
      expectParity(planWeek(ctx, i.weekStart, i.position, i.targetTSS, i.profile, { avoiding: i.avoiding, test: i.test, status: i.status }), c);
    }
  });

  it("picks workouts, long rides and strength pools", () => {
    const file = loadGolden("planning/picks");
    const ctx = goldenContext(file);
    for (const c of file.cases) {
      const i = c.input;
      if (c.name.startsWith("pick-")) {
        const t = pick(ctx, i.category, i.max, i.desired, i.variant, i.seed, new Set(i.avoid), i.intensity);
        expectParity({ id: t?.id }, c);
      } else {
        const t = longRide(ctx, i.position, i.profile, i.test, i.max, i.desired, i.seed, new Set(i.avoid), i.sprints);
        expectParity(
          {
            id: t?.id,
            strengthPool: strengthTemplates(ctx, i.position, i.profile).map((s) => s.id),
            durability: durabilityTemplate(ctx, i.profile, i.max)?.id,
          },
          c,
        );
      }
    }
  });
});
