// The fatigue time constant fitted from the rider's own year (spec/engine/training-load.md), ported from
// FatigueFit.swift: for each candidate, how well fitness and fatigue together explain the power of their hard rides.
import type { EngineContext } from "../core/context";
import { addSeconds, type Instant } from "../core/calendar";
import type { Activity } from "../core/models";
import { maxBy, sortedBy } from "../core/swift";
import { FATIGUE_DAYS, fitnessSeries } from "./fitness";
import { mergeCurves } from "./powerCurve";

export const FATIGUE_FIT = {
  historyDays: 365,
  minimumEfforts: 20,
  candidates: [4, 5, 6, 7, 8, 9, 10, 11, 12],
  margin: 0.01,
  hardShare: 0.85,
  durations: [300, 1200],
  settleDays: 90,
};
const F = FATIGUE_FIT;

/** Undefined without a year of history, enough hard rides, or a constant clearly better than the default. */
export function fitFatigueDays(ctx: EngineContext, activities: readonly Activity[]): number | undefined {
  const now = ctx.now;
  const rides = sortedBy(activities.filter((a) => a.startDate <= now), (a, b) => a.startDate < b.startDate);
  const first = rides[0];
  if (!first || ctx.cal.daysBetween(first.startDate, now) < F.historyDays) return undefined;
  const start = ctx.cal.startOfDay(first.startDate);
  const settled = ctx.cal.addDays(start, F.settleDays);
  const efforts = fatiguePerformances(ctx, rides).filter(([d]) => d >= settled);
  if (efforts.length < F.minimumEfforts) return undefined;
  const scores = F.candidates.map((days) => {
    const series = fitnessSeries(ctx, rides, start, now, { fatigueDays: days });
    // Yesterday's fitness and fatigue, as form uses them: today's ride doesn't make today's legs.
    const before = new Map<Instant, [number, number]>();
    for (let i = 1; i < series.length; i++) before.set(series[i]!.date, [series[i - 1]!.fitness, series[i - 1]!.fatigue]);
    const rows: [number, number, number][] = [];
    for (const [day, watts] of efforts) {
      const b = before.get(day);
      if (b) rows.push([b[0], b[1], watts]);
    }
    return [days, explainedVariance(rows)] as const;
  });
  const best = maxBy(scores, (a, b) => a[1] < b[1]);
  const standard = scores.find((s) => s[0] === FATIGUE_DAYS);
  if (!best || !standard || !(best[1] - standard[1] >= F.margin)) return undefined;
  return best[0];
}

/** Each hard ride's best power at 5 or 20 minutes (whichever is closer to its 90-day best), by day. */
export function fatiguePerformances(ctx: EngineContext, rides: readonly Activity[]): [Instant, number][] {
  const out: [Instant, number][] = [];
  rides.forEach((ride, index) => {
    const curve = ride.meanMax;
    if (!curve) return;
    const since = addSeconds(ride.startDate, -90 * 86_400);
    const prior = mergeCurves(rides.slice(0, index).filter((r) => r.startDate >= since && r.meanMax).map((r) => r.meanMax!));
    const shares: [number, number][] = [];
    for (const d of F.durations) {
      const watts = curve[String(d)];
      const best = prior[String(d)];
      if (watts === undefined || best === undefined || !(best > 0) || !(watts > 0)) continue;
      shares.push([watts / best, curve["1200"] ?? watts]);
    }
    const pick = maxBy(shares, (a, b) => a[0] < b[0]);
    if (!pick || !(pick[0] >= F.hardShare)) return;
    out.push([ctx.cal.startOfDay(ride.startDate), pick[1]]);
  });
  return out;
}

/** R² of power regressed on fitness and fatigue. */
export function explainedVariance(rows: readonly [number, number, number][]): number {
  if (rows.length <= 3) return 0;
  const n = rows.length;
  let a1 = 0;
  for (const r of rows) a1 += r[0];
  let a2 = 0;
  for (const r of rows) a2 += r[1];
  let ay = 0;
  for (const r of rows) ay += r[2];
  const m1 = a1 / n;
  const m2 = a2 / n;
  const my = ay / n;
  let s11 = 0, s22 = 0, s12 = 0, s1y = 0, s2y = 0, syy = 0;
  for (const [a, b, y] of rows) {
    const da = a - m1, db = b - m2, dy = y - my;
    s11 += da * da; s22 += db * db; s12 += da * db; s1y += da * dy; s2y += db * dy; syy += dy * dy;
  }
  const det = s11 * s22 - s12 * s12;
  if (!(det > 0) || !(syy > 0)) return 0;
  const k1 = (s1y * s22 - s2y * s12) / det;
  const k2 = (s2y * s11 - s1y * s12) / det;
  return (k1 * s1y + k2 * s2y) / syy;
}
