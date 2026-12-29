// Parity with ZephyrKit's FTP prediction and its log, the fitted fatigue constant and RPE calibration
// (Golden/PredictionGoldenTests.swift).
import { describe, it } from "vitest";
import {
  explainedVariance,
  fatiguePerformances,
  fitFatigueDays,
  fitRPECalibration,
  type FTPPredictionRecord,
  isPredictionHit,
  predictFTP,
  predictionTuning,
  ratedRides,
  riderResponse,
  updatePredictionLog,
} from "../src/index";
import { expectParity, goldenContext, loadGolden } from "./support/golden";

const orNone = <T>(v: T | null | undefined): T | undefined => (v === null ? undefined : v);

describe("metrics prediction parity", () => {
  it("predicts FTP four weeks out", () => {
    const file = loadGolden("metrics/ftp-prediction");
    const ctx = goldenContext(file);
    for (const c of file.cases) {
      const i = c.input;
      const tuning = orNone<any>(i.tuning);
      const { response, basis } = riderResponse(ctx, i.history, i.fitness, tuning?.response);
      expectParity({ prediction: predictFTP(ctx, i.currentFTP, i.history, i.fitness, i.forecast, tuning), response, basis }, c);
    }
  });

  it("logs, checks and tunes predictions", () => {
    const file = loadGolden("metrics/ftp-prediction-log");
    const ctx = goldenContext(file);
    for (const c of file.cases) {
      if (c.name.startsWith("tuning")) {
        expectParity({ tuning: predictionTuning(c.input.records) }, c);
        continue;
      }
      let records: FTPPredictionRecord[] = [];
      const after: unknown[] = [];
      for (const s of c.input.steps) {
        const r = updatePredictionLog(ctx, records, orNone(s.prediction), s.currentFTP, s.eFTP, s.today);
        records = r.records;
        after.push({ changed: r.changed, count: records.length, last: records.at(-1) });
      }
      expectParity({ after, records, tuning: predictionTuning(records), hits: records.map((r) => isPredictionHit(r) ?? null) }, c);
    }
  });

  it("fits the fatigue constant", () => {
    const file = loadGolden("metrics/fatigue-fit");
    for (const c of file.cases) {
      if (c.name.startsWith("explained")) {
        expectParity(explainedVariance(c.input.rows), c);
        continue;
      }
      const ctx = { ...goldenContext(file), now: c.input.now };
      expectParity({ fit: fitFatigueDays(ctx, c.input.activities), performances: fatiguePerformances(ctx, c.input.activities) }, c);
    }
  });

  it("calibrates session RPE", () => {
    const file = loadGolden("metrics/rpe-calibration");
    for (const c of file.cases) expectParity({ fit: fitRPECalibration(c.input.activities), rated: ratedRides(c.input.activities) }, c);
  });
});
