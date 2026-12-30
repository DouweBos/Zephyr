// What a test ride measures, from its per-second power (spec/engine/fitness-tests.md), ported from FitnessTest.swift.
import type { FitnessTest } from "../core/models";
import { int, round } from "../core/swift";
import { CP_FTP_FACTOR, TWENTY_MINUTE_FACTOR } from "./criticalPower";
import { meanMax, powerCurveLabel, type PowerCurve } from "./powerCurve";

/** Changes smaller than this are within test-to-test noise. */
export const TEST_NOISE = 0.03;

export interface TestResult {
  label: string;
  watts?: number;
  percent?: number;
  /** A value that is neither watts nor a percentage, already formatted. */
  value?: string;
  /** Typical error of the number, as a fraction. */
  uncertainty?: number;
  note?: string;
}

/** Whether the ride ends when the rider can no longer hold the target. */
export const endsOnFailure = (test: FitnessTest): boolean => test === "ramp";

/** How far a single test's FTP typically sits from the rider's true threshold, as a fraction. */
export function testUncertainty(test: FitnessTest): number | undefined {
  return test === "ramp" ? 0.08 : test === "ftp20" || test === "criticalPower" ? 0.05 : undefined;
}

/** The FTP the test points to, from a ride's best powers; absent for tests that don't estimate it. */
export function testFTPFromCurve(test: FitnessTest, curve: PowerCurve): number | undefined {
  const best = (s: number) => {
    const v = curve[String(s)];
    return v !== undefined && v > 0 ? v : undefined;
  };
  switch (test) {
    case "ramp": {
      const b = best(60);
      return b === undefined ? undefined : round(b * 0.75);
    }
    case "ftp20": {
      const b = best(1200);
      return b === undefined ? undefined : round(b * TWENTY_MINUTE_FACTOR);
    }
    case "criticalPower": {
      // Two-point critical power from the 3- and 12-minute efforts: the slope of work against time.
      const three = best(180);
      const twelve = best(720);
      if (three === undefined || twelve === undefined || !(twelve < three)) return undefined;
      const cp = (twelve * 720 - three * 180) / 540;
      return cp > 0 ? round(cp * CP_FTP_FACTOR) : undefined;
    }
    default:
      return undefined;
  }
}

export function testFTP(test: FitnessTest, power: readonly number[]): number | undefined {
  return testFTPFromCurve(test, meanMax(power, [60, 180, 720, 1200]));
}

/** Threshold heart rate from the 20-minute test: the mean HR over the rider's best 20 minutes of power. */
export function testThresholdHeartRate(test: FitnessTest, power: readonly number[], heartRate: readonly number[]): number | undefined {
  const window = 1200;
  if (test !== "ftp20" || power.length < window || heartRate.length < window) return undefined;
  let sum = 0;
  for (let i = 0; i < window; i++) sum += power[i]!;
  let best: [number, number] = [sum, 0];
  for (let i = window; i < power.length; i++) {
    sum += power[i]! - power[i - window]!;
    if (sum > best[0]) best = [sum, i - window + 1];
  }
  const end = Math.min(best[1] + window, heartRate.length);
  const beats = heartRate.slice(best[1], end).filter((b) => b > 0);
  if (beats.length < Math.trunc((window * 8) / 10)) return undefined;
  let total = 0;
  for (const b of beats) total += b;
  return int(round(total / beats.length));
}

/** Whether a test's FTP differs from the current one by more than test noise. */
export function isRealFTPChange(next: number, current: number): boolean {
  return current > 0 && Math.abs(next - current) / current >= TEST_NOISE;
}

/** The numbers to show after the ride. */
export function testResults(
  test: FitnessTest,
  power: readonly number[],
  weightKg?: number,
  heartRate: readonly number[] = [],
): TestResult[] {
  switch (test) {
    case "ramp":
    case "ftp20":
    case "criticalPower": {
      const out: TestResult[] = [];
      const ftp = testFTP(test, power);
      if (ftp !== undefined) out.push(result({ label: "FTP", watts: ftp, uncertainty: testUncertainty(test) }));
      const threshold = testThresholdHeartRate(test, power, heartRate);
      if (threshold !== undefined) out.push({ label: "Threshold HR", value: `${threshold} bpm` });
      return out;
    }
    case "anaerobic": {
      const bests = meanMax(power, [20, 60, 300]);
      const out: TestResult[] = [];
      for (const s of [20, 60, 300]) {
        const b = bests[String(s)];
        if (b !== undefined) out.push({ label: powerCurveLabel(s), watts: round(b) });
      }
      return out;
    }
    case "aerobicDurability":
    case "anaerobicDurability":
      return durability(test, power, weightKg);
    default:
      return [];
  }
}

function result(r: TestResult): TestResult {
  const out: TestResult = { label: r.label };
  for (const k of ["watts", "percent", "value", "uncertainty", "note"] as const) if (r[k] !== undefined) (out as any)[k] = r[k];
  return out;
}

function best(power: readonly number[], seconds: number): number | undefined {
  const v = meanMax(power, [seconds])[String(seconds)];
  return v !== undefined && v > 0 ? v : undefined;
}

function bestWithStart(power: readonly number[], seconds: number): [number, number] | undefined {
  if (power.length < seconds) return undefined;
  let window = 0;
  for (let i = 0; i < seconds; i++) window += power[i]!;
  let top: [number, number] = [window, 0];
  for (let i = seconds; i < power.length; i++) {
    window += power[i]! - power[i - seconds]!;
    if (window > top[0]) top = [window, i - seconds + 1];
  }
  return top[0] > 0 ? [top[0] / seconds, top[1]] : undefined;
}

function durability(test: FitnessTest, power: readonly number[], weightKg?: number): TestResult[] {
  const duration = test === "aerobicDurability" ? 720 : 20;
  const half = Math.trunc(power.length / 2);
  if (!(half > duration)) return [];
  const fresh = best(power.slice(0, half), duration);
  const tiredStart = bestWithStart(power.slice(half), duration);
  if (fresh === undefined || tiredStart === undefined || !(fresh > 0)) return [];
  const [tired, start] = tiredStart;
  const ratio = tired / fresh;
  const results: TestResult[] = [
    { label: `Fresh ${powerCurveLabel(duration)}`, watts: round(fresh) },
    { label: `Tired ${powerCurveLabel(duration)}`, watts: round(tired) },
    result({
      label: "Durability",
      percent: round(ratio * 100),
      note: Math.abs(1 - ratio) < TEST_NOISE ? "Within test noise: no real drop" : undefined,
    }),
  ];
  // The drop only means something next to how much work came before it.
  if (weightKg !== undefined && weightKg > 0) {
    let joules = 0;
    for (let i = 0; i < half + start; i++) joules += power[i]!;
    results.push({ label: "Work before", value: `${int(round(joules / 1000 / weightKg))} kJ/kg` });
  }
  return results;
}

/** "285 W ± 14", "91%", or the preformatted value. */
export function formatTestResult(r: TestResult): string {
  if (r.watts !== undefined) {
    return r.uncertainty !== undefined
      ? `${int(r.watts)} W ± ${int(round(r.watts * r.uncertainty))}`
      : `${int(r.watts)} W`;
  }
  if (r.percent !== undefined) return `${int(r.percent)}%`;
  return r.value ?? "–";
}
