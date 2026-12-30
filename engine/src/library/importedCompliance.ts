// Scores a ride recorded elsewhere (Strava, Garmin) against its planned workout with the rules a ride in Zephyr uses,
// ported from ImportedCompliance.swift and ComplianceTracker: the workout is laid over the power stream where it fits
// best, then each second is booked against its step.
import type { Activity, ActivityStreams, RideVariant, StepKind, WorkoutTemplate } from "../core/models";
import { isRideSport } from "../core/models";
import { normalizedPower, powerTSS } from "../metrics/load";
import { timeInZonesOfStream } from "../metrics/summary";
import { COMPLIANCE_MINIMUM_SEC, type ComplianceInterval, type WorkoutCompliance } from "./compliance";
import { stepsFor } from "./workout";

/** Offsets are tried this far apart, then the best is refined to the second. */
export const COARSE_STEP_SEC = 5;
/** A ride shorter than this share of the workout isn't scored: too little of it was ridden to judge. */
export const MINIMUM_COVERAGE = 0.5;

export interface Resolved {
  index: number;
  durationSec: number;
  kind: StepKind;
  lowWatts: number;
  highWatts: number;
  allOut: boolean;
  freeRide: boolean;
}

/** The workout's steps in watts, as the workout player resolves them. */
export function resolvedIntervals(template: WorkoutTemplate, ftp: number, variant: RideVariant): Resolved[] {
  return stepsFor(template, variant).map((s, index) => ({
    index,
    durationSec: s.durationSec,
    kind: s.kind,
    lowWatts: s.powerLow * ftp,
    highWatts: s.powerHigh * ftp,
    allOut: s.allOut,
    freeRide: s.freeRide,
  }));
}

/** The target `offset` seconds into a step: warm-ups, cool-downs and ramps climb, everything else holds the middle. */
export function targetAt(i: Resolved, offset: number): number {
  if ((i.kind !== "warmup" && i.kind !== "cooldown" && i.kind !== "ramp") || i.durationSec <= 0) return (i.lowWatts + i.highWatts) / 2;
  const progress = Math.min(Math.max(offset, 0), i.durationSec) / i.durationSec;
  return i.lowWatts + (i.highWatts - i.lowWatts) * progress;
}

/** The stream as one value a second from its start; gaps (auto-pause) read as zero. */
export function perSecond(streams: ActivityStreams): number[] | undefined {
  const { power, time } = streams;
  if (!power || power.length === 0 || power.length !== time.length) return undefined;
  const first = time[0]!;
  const last = time[time.length - 1]!;
  if (last < first) return undefined;
  const series = new Array<number>(last - first + 1).fill(0);
  for (let k = 0; k < time.length; k++) series[time[k]! - first] = power[k]!;
  return series;
}

/** Squared error between the power and the targets laid from `start`; seconds past the ride's end read as zero. */
export function offsetError(power: readonly number[], targets: readonly (number | null)[], start: number): number {
  let sum = 0;
  for (let k = 0; k < targets.length; k++) {
    const t = targets[k];
    if (t === null || t === undefined) continue;
    const w = start + k < power.length ? power[start + k]! : 0;
    sum += (w - t) * (w - t);
  }
  return sum;
}

/** Where the workout starts in the ride: the offset with the least squared error between power and target. */
export function bestOffset(power: readonly number[], targets: readonly (number | null)[]): number {
  const latest = Math.max(0, power.length - targets.length);
  const error = (start: number) => offsetError(power, targets, start);
  let best = 0;
  let bestError = Infinity;
  for (let s = 0; s <= latest; s += COARSE_STEP_SEC) {
    const e = error(s);
    if (e < bestError) [best, bestError] = [s, e];
  }
  for (let s = Math.max(0, best - COARSE_STEP_SEC + 1); s <= Math.min(latest, best + COARSE_STEP_SEC - 1); s++) {
    const e = error(s);
    if (e < bestError) [best, bestError] = [s, e];
  }
  return best;
}

/** Each second's target, null where the step is free riding. */
export function workoutTargets(intervals: readonly Resolved[]): (number | null)[] {
  const targets: (number | null)[] = [];
  for (const i of intervals) for (let o = 0; o < i.durationSec; o++) targets.push(i.freeRide ? null : targetAt(i, o));
  return targets;
}

/** Undefined without a power stream, when already scored, or when under half the workout was ridden. */
export function scoreImported(
  activity: Activity,
  template: WorkoutTemplate,
  variant: RideVariant,
  ftp: number,
  plannedTSS?: number,
): WorkoutCompliance | undefined {
  if (!isRideSport(activity.sport) || activity.compliance !== undefined || !(ftp > 0) || !activity.streams) return undefined;
  const power = perSecond(activity.streams);
  if (!power) return undefined;
  const intervals = resolvedIntervals(template, ftp, variant);
  const targets = workoutTargets(intervals);
  if (targets.length === 0 || power.length < targets.length * MINIMUM_COVERAGE) return undefined;
  return scoreFrom(power, intervals, bestOffset(power, targets), ftp, plannedTSS);
}

/** The workout booked second by second against the power from `start`; seconds past the ride's end aren't scored. */
export function scoreFrom(
  power: readonly number[],
  intervals: readonly Resolved[],
  start: number,
  ftp: number,
  plannedTSS?: number,
): WorkoutCompliance {
  const entries = new Map<number, { seconds: number; power: number; target: number; counts: boolean; allOut: boolean }>();
  const window: number[] = [];
  let second = 0;
  for (const i of intervals) {
    for (let o = 0; o < i.durationSec; o++, second++) {
      const index = start + second;
      if (index >= power.length) continue;
      window.push(power[index]!);
      if (i.freeRide) continue;
      const entry = entries.get(i.index) ?? {
        seconds: 0,
        power: 0,
        target: 0,
        counts: i.kind === "interval" || i.kind === "steady" || i.kind === "ramp",
        allOut: i.allOut,
      };
      entry.seconds += 1;
      entry.power += power[index]!;
      entry.target += targetAt(i, o);
      entries.set(i.index, entry);
    }
  }
  const out: ComplianceInterval[] = [...entries.entries()]
    .sort((a, b) => a[0] - b[0])
    .filter(([, e]) => e.counts && e.seconds >= COMPLIANCE_MINIMUM_SEC)
    .map(([index, e]) => ({ index, seconds: e.seconds, averageWatts: e.power / e.seconds, targetWatts: e.target / e.seconds, allOut: e.allOut }));
  const np = normalizedPower(window);
  const actualTSS = np === undefined ? undefined : powerTSS(window.length, np, ftp);
  const compliance: WorkoutCompliance = { intervals: out, timeInZone: timeInZonesOfStream(window, ftp) };
  if (actualTSS !== undefined && plannedTSS !== undefined && plannedTSS > 0) compliance.loadRatio = actualTSS / plannedTSS;
  if (plannedTSS !== undefined) compliance.plannedTSS = plannedTSS;
  if (actualTSS !== undefined) compliance.actualTSS = actualTSS;
  return compliance;
}
