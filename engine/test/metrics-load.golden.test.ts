// Parity with ZephyrKit's training load, fitness and forecast (Golden/LoadGoldenTests.swift).
import { describe, expect, it } from "vitest";
import {
  type AthleteProfile,
  fatigueTimeConstant,
  fitnessForecast,
  fitnessSeries,
  formState,
  heartRateTSS,
  heartRateTSSFromAverage,
  normalizedPower,
  powerTSS,
  rampRate,
  scoreActivity,
  thresholdHeartRate,
} from "../src/index";
import { expectParity, goldenContext, loadGolden } from "./support/golden";
import { expand, fixture } from "./support/metrics";

describe("metrics load parity", () => {
  it("has the fixture histories", () => {
    const file = loadGolden("metrics/fixtures");
    expect(file.cases.length).toBe(6);
  });

  it("computes NP, TSS and hrTSS", () => {
    const file = loadGolden("metrics/load");
    for (const c of file.cases) {
      const i = c.input;
      const stream = i.segments ? expand(i.segments) : i.power;
      const np = normalizedPower(stream);
      expectParity(
        {
          np,
          tss: powerTSS(i.durationSec, np ?? 0, i.ftp),
          hrTSS: heartRateTSS(i.heart, i.threshold),
          hrTSSAverage: heartRateTSSFromAverage(i.durationSec, i.averageHR, i.threshold),
        },
        c,
      );
    }
  });

  it("scores activities", () => {
    const file = loadGolden("metrics/scoring");
    const ctx = goldenContext(file);
    for (const c of file.cases) {
      const i = c.input;
      if (i.fixture) {
        const { activity, method } = scoreActivity(ctx, fixture(i.fixture)[i.index]!, i.ftp, i.profile);
        expectParity(
          { tss: activity.tss, method, normalizedPower: activity.normalizedPower, avgPower: activity.avgPower, meanMax: activity.meanMax },
          c,
        );
      } else {
        expectParity(scoreActivity(ctx, i.activity, i.ftp, i.profile), c);
      }
    }
  });

  it("runs the fitness series", () => {
    const file = loadGolden("metrics/fitness");
    const ctx = goldenContext(file);
    for (const c of file.cases) {
      const i = c.input;
      if (c.name === "form-states") expectParity(i.forms.map(formState), c);
      else if (c.name === "rider-constants")
        expectParity(i.profiles.map((p: AthleteProfile) => [thresholdHeartRate(p), fatigueTimeConstant(p)]), c);
      else {
        const points = fitnessSeries(ctx, i.activities ?? fixture(i.fixture), i.start, i.end, {
          initialFitness: i.initialFitness,
          initialFatigue: i.initialFatigue,
          fatigueDays: i.fatigueDays,
        });
        expectParity({ points, rampRate: rampRate(points, i.rampDays) }, c);
      }
    }
  });

  it("forecasts fitness through the plan", () => {
    const file = loadGolden("metrics/forecast");
    const ctx = goldenContext(file);
    for (const c of file.cases) expectParity(fitnessForecast(ctx, c.input.today, c.input.plan, c.input.end, c.input.fatigueDays), c);
  });
});
