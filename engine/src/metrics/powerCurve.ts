// The mean-max power curve (spec/engine/ftp-estimation.md), ported from PowerCurve.swift. Curves are keyed by seconds
// as strings ("60"), as Swift encodes `[Int: Double]`.
import type { Activity, Instant } from "../core/models";
import { idiv } from "../core/swift";

export type PowerCurve = Record<string, number>;

/** Durations in seconds the app tracks, from a 1 s sprint to an hour and a half. */
export const POWER_CURVE_DURATIONS = [
  1, 5, 10, 15, 20, 30, 45, 60, 90, 120, 180, 240, 300, 420, 600, 720, 900, 1200, 1800, 2400, 3600, 5400,
];

/** Best average power for each duration that fits in the stream, by a sliding window. */
export function meanMax(power: readonly number[], durations: readonly number[] = POWER_CURVE_DURATIONS): PowerCurve {
  const result: PowerCurve = {};
  for (const duration of durations) {
    if (duration > power.length) continue;
    let window = 0;
    for (let i = 0; i < duration; i++) window += power[i]!;
    let best = window;
    for (let i = duration; i < power.length; i++) {
      window += power[i]! - power[i - duration]!;
      best = Math.max(best, window);
    }
    result[String(duration)] = best / duration;
  }
  return result;
}

/** The best value per duration across curves. */
export function mergeCurves(curves: readonly PowerCurve[]): PowerCurve {
  const merged: PowerCurve = {};
  for (const curve of curves) {
    for (const [duration, watts] of Object.entries(curve)) merged[duration] = Math.max(merged[duration] ?? 0, watts);
  }
  return merged;
}

/** The curve over activities that started on or after `since`. */
export function curveSince(activities: readonly Activity[], since: Instant): PowerCurve {
  return mergeCurves(activities.filter((a) => a.startDate >= since && a.meanMax).map((a) => a.meanMax!));
}

/** "5s", "5m", "1m30s", "1h", "1h30m". */
export function powerCurveLabel(seconds: number): string {
  if (seconds < 60) return `${seconds}s`;
  if (seconds < 3600) return seconds % 60 === 0 ? `${idiv(seconds, 60)}m` : `${idiv(seconds, 60)}m${seconds % 60}s`;
  return seconds % 3600 === 0 ? `${idiv(seconds, 3600)}h` : `${idiv(seconds, 3600)}h${idiv(seconds % 3600, 60)}m`;
}
