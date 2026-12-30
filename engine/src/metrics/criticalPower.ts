// The two-parameter critical power model fitted to the power curve, which gives an FTP estimate without a test
// (spec/engine/ftp-estimation.md), ported from CriticalPower.swift.
import type { EngineContext } from "../core/context";
import { addSeconds, type Instant } from "../core/calendar";
import type { Activity } from "../core/models";
import { idiv, round } from "../core/swift";
import { mergeCurves, type PowerCurve } from "./powerCurve";

export type CriticalPowerMethod = "criticalPower" | "twentyMinute" | "insufficientData";
/** How far to trust it: bests from training alone run low as they age. */
export type EstimateConfidence = "good" | "lowered" | "low";

export interface CriticalPowerEstimate {
  /** Watts: what you can sustain for a long time. */
  criticalPower: number;
  /** Joules: the work you can do above CP before you're empty. */
  wPrime: number;
  eFTP: number;
  method: CriticalPowerMethod;
  /** Durations that fed the fit. */
  pointsUsed: number;
  /** Days since the last ride with a near-best effort in the fit range; absent when it wasn't looked at. */
  lastHardEffortDaysAgo?: number;
  confidence: EstimateConfidence;
}

/** Efforts between 3 and 20 minutes fit the model best. */
export const CP_FIT_RANGE: readonly [number, number] = [180, 1200];
/** Lactate steady state sits 5–11% below CP; 0.95 also agrees with the 0.93 × 20-minute factor on the same ride. */
export const CP_FTP_FACTOR = 0.95;
/** Between the 95% convention and the 88–91% that matches lactate steady state (FitnessTest.twentyMinuteFactor). */
export const TWENTY_MINUTE_FACTOR = 0.93;
/** A fit needs an effort this long: fits on shorter ones alone overestimate CP. */
export const CP_LONGEST_EFFORT_NEEDED = 720;
const HARD_EFFORT_SHARE = 0.95;
const FRESH_DAYS = 28;
const STALE_DAYS = 56;

const inFitRange = (d: number) => d >= CP_FIT_RANGE[0] && d <= CP_FIT_RANGE[1];

/** Least squares on work = CP·t + W′ over the curve's points in the fit range, else 0.93 × the 20-minute best. */
export function estimateCriticalPower(curve: PowerCurve): CriticalPowerEstimate {
  const points = Object.entries(curve)
    .map(([k, v]) => [Number(k), v] as const)
    .filter(([k, v]) => inFitRange(k) && v > 0)
    .sort((a, b) => a[0] - b[0]);
  if (points.length >= 3 && points[points.length - 1]![0] >= CP_LONGEST_EFFORT_NEEDED) {
    const n = points.length;
    const t = points.map(([k]) => k);
    const work = points.map(([k, v]) => k * v);
    let st = 0;
    for (const x of t) st += x;
    let sw = 0;
    for (const x of work) sw += x;
    const meanT = st / n;
    const meanW = sw / n;
    let covariance = 0;
    for (let i = 0; i < n; i++) covariance += (t[i]! - meanT) * (work[i]! - meanW);
    let variance = 0;
    for (const x of t) variance += (x - meanT) * (x - meanT);
    if (variance > 0) {
      const cp = covariance / variance;
      const wPrime = meanW - cp * meanT;
      // A fit on submaximal efforts can come out absurd; only trust a physiological one.
      if (cp > 50 && wPrime > 2000 && wPrime < 60000) {
        return { criticalPower: cp, wPrime, eFTP: round(cp * CP_FTP_FACTOR), method: "criticalPower", pointsUsed: n, confidence: "good" };
      }
    }
  }
  const twenty = curve["1200"];
  if (twenty !== undefined && twenty > 0) {
    return {
      criticalPower: (twenty * TWENTY_MINUTE_FACTOR) / CP_FTP_FACTOR,
      wPrime: 0,
      eFTP: round(twenty * TWENTY_MINUTE_FACTOR),
      method: "twentyMinute",
      pointsUsed: 1,
      confidence: "good",
    };
  }
  return { criticalPower: 0, wPrime: 0, eFTP: 0, method: "insufficientData", pointsUsed: 0, confidence: "good" };
}

/** The estimate from the 90 days to `ctx.now`, its confidence lowered when its hard efforts are getting old. */
export function estimateCriticalPowerFrom(ctx: EngineContext, activities: readonly Activity[]): CriticalPowerEstimate {
  const now = ctx.now;
  const since = addSeconds(now, -90 * 86_400);
  const window = activities.filter((a) => a.startDate >= since && a.startDate <= now);
  const curve = mergeCurves(window.filter((a) => a.meanMax).map((a) => a.meanMax!));
  const result = estimateCriticalPower(curve);
  if (result.method === "insufficientData") return result;
  const hard = window.filter((a) => {
    if (!a.meanMax) return false;
    return Object.entries(a.meanMax).some(
      ([d, watts]) => inFitRange(Number(d)) && watts >= HARD_EFFORT_SHARE * (curve[d] ?? Infinity),
    );
  });
  if (hard.length === 0) return result;
  let last = hard[0]!.startDate;
  for (const a of hard) if (a.startDate > last) last = a.startDate;
  const days = ctx.cal.daysBetween(last, now);
  result.lastHardEffortDaysAgo = days;
  result.confidence = days <= FRESH_DAYS ? "good" : days <= STALE_DAYS ? "lowered" : "low";
  return result;
}

/** "Last hard effort 6 weeks ago, so it may read low"; absent while it's fresh. */
export function confidenceNote(estimate: CriticalPowerEstimate): string | undefined {
  if (estimate.confidence === "good" || estimate.lastHardEffortDaysAgo === undefined) return undefined;
  const weeks = idiv(estimate.lastHardEffortDaysAgo, 7);
  return `Last hard effort ${weeks} weeks ago, so it may read ${estimate.confidence === "low" ? "well " : ""}low`;
}

/** FTP over time: the estimate from the trailing 90-day curve at the end of each week, oldest first. */
export function eftpHistory(ctx: EngineContext, activities: readonly Activity[], weeks: number, end: Instant): [Instant, number][] {
  const out: [Instant, number][] = [];
  for (let offset = weeks - 1; offset >= 0; offset--) {
    const date = ctx.cal.addDays(end, -7 * offset);
    const since = ctx.cal.addDays(date, -90);
    const curve = mergeCurves(
      activities.filter((a) => a.startDate >= since && a.startDate <= date && a.meanMax).map((a) => a.meanMax!),
    );
    const estimate = estimateCriticalPower(curve);
    if (estimate.eFTP > 0) out.push([date, estimate.eFTP]);
  }
  return out;
}
