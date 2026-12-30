// Parity with ZephyrKit's power curve, critical power and fitness tests (Golden/CurveGoldenTests.swift).
import { describe, it } from "vitest";
import {
  confidenceNote,
  type CriticalPowerEstimate,
  curveSince,
  eftpHistory,
  estimateCriticalPower,
  estimateCriticalPowerFrom,
  type FitnessTest,
  formatTestResult,
  isRealFTPChange,
  meanMax,
  mergeCurves,
  powerCurveLabel,
  testFTP,
  testFTPFromCurve,
  testResults,
  type TestResult,
  testThresholdHeartRate,
} from "../src/index";
import { expectParity, goldenContext, loadGolden } from "./support/golden";
import { expand, fixture } from "./support/metrics";

const TESTS: FitnessTest[] = ["ramp", "ftp20", "criticalPower", "anaerobic", "aerobicDurability", "anaerobicDurability", "warmup"];
const withNote = (e: CriticalPowerEstimate) => ({ ...e, note: confidenceNote(e) });
const formatted = (rs: TestResult[]) => rs.map((r) => ({ ...r, formatted: formatTestResult(r) }));

describe("metrics curve parity", () => {
  it("builds power curves", () => {
    const file = loadGolden("metrics/curve");
    for (const c of file.cases) {
      const i = c.input;
      if (c.name === "labels") expectParity(i.seconds.map(powerCurveLabel), c);
      else if (c.name.startsWith("since"))
        expectParity({ since: curveSince(i.activities, i.since), merged: mergeCurves(i.activities.filter((a: any) => a.meanMax).map((a: any) => a.meanMax)) }, c);
      else expectParity(meanMax(i.segments ? expand(i.segments) : i.power, i.durations), c);
    }
  });

  it("fits critical power", () => {
    const file = loadGolden("metrics/critical-power");
    for (const c of file.cases) expectParity(withNote(estimateCriticalPower(c.input.curve)), c);
  });

  it("estimates eFTP and its history", () => {
    const file = loadGolden("metrics/eftp");
    for (const c of file.cases) {
      const ctx = { ...goldenContext(file), now: c.input.now };
      const activities = c.input.activities ?? fixture(c.input.fixture);
      expectParity(
        { estimate: withNote(estimateCriticalPowerFrom(ctx, activities)), history: eftpHistory(ctx, activities, c.input.weeks, c.input.now) },
        c,
      );
    }
  });

  it("turns test rides into results", () => {
    const file = loadGolden("metrics/fitness-tests");
    for (const c of file.cases) {
      const i = c.input;
      if (c.name === "real-change") expectParity(i.pairs.map(([a, b]: number[]) => isRealFTPChange(a!, b!)), c);
      else if (c.name.startsWith("curve")) expectParity(TESTS.map((t) => testFTPFromCurve(t, i.curve) ?? null), c);
      else {
        const p = expand(i.power);
        const h = expand(i.heart);
        expectParity(
          {
            ftp: testFTP(i.test, p),
            thresholdHeartRate: testThresholdHeartRate(i.test, p, h),
            results: formatted(testResults(i.test, p, undefined, h)),
            resultsWithWeight: formatted(testResults(i.test, p, i.weightKg, h)),
          },
          c,
        );
      }
    }
  });
});
