// The numbers a dashboard shows besides fitness and form (spec/engine/training-summary.md), ported from
// TrainingSummary.swift. Zone maps are keyed by zone index as strings ("2"), as Swift encodes `[Int: Int]`.
import type { Instant } from "../core/calendar";
import type { Activity, WorkoutStep } from "../core/models";
import { isRideSport } from "../core/models";
import { target } from "../library/notation";
import type { FitnessPoint } from "./fitness";
import { curveSince, mergeCurves } from "./powerCurve";
import { HEART_RATE_ZONES, powerZone } from "./zones";

export interface ActivityTotals {
  activities: number;
  seconds: number;
  distanceM: number;
  elevationM: number;
  tss: number;
}

export type TrendDirection = "improving" | "holding" | "dropping";

export interface FitnessTrend {
  direction: TrendDirection;
  /** Fitness points gained (or lost) over the window. */
  change: number;
}

export const TREND_HEADLINES: Record<TrendDirection, string> = {
  improving: "Your fitness is improving",
  holding: "Your fitness is holding",
  dropping: "Your fitness is dropping",
};

/** A duration where the recent best beats everything before it. */
export interface PowerRecord {
  seconds: number;
  watts: number;
  previous: number;
}

export type ZoneSeconds = Record<string, number>;

export function summaryTotals(activities: readonly Activity[], start: Instant, end: Instant): ActivityTotals {
  const totals: ActivityTotals = { activities: 0, seconds: 0, distanceM: 0, elevationM: 0, tss: 0 };
  for (const a of activities) {
    if (!(a.startDate >= start && a.startDate < end)) continue;
    totals.activities += 1;
    totals.seconds += a.movingSec ?? a.durationSec;
    totals.distanceM += a.distanceM ?? 0;
    totals.elevationM += a.elevationM ?? 0;
    totals.tss += a.tss ?? 0;
  }
  return totals;
}

/** A heart-rate stream or at least an average. */
export function hasHeartRate(a: Activity): boolean {
  return (a.streams?.heartRate?.some((b) => b > 0) ?? false) || (a.avgHeartRate ?? 0) > 0;
}

const add = (zones: ZoneSeconds, zone: number, seconds: number) => {
  zones[String(zone)] = (zones[String(zone)] ?? 0) + seconds;
};

/**
 * Seconds per power zone (1–7). Power streams count second by second; a ride without one counts by its planned
 * workout's steps when it has one and no heart rate, else wholly in the zone of its intensity factor.
 */
export function timeInZones(
  activities: readonly Activity[],
  ftp: number,
  plannedSteps: (a: Activity) => WorkoutStep[] | undefined = () => undefined,
): ZoneSeconds {
  if (!(ftp > 0)) return {};
  const zones: ZoneSeconds = {};
  for (const a of activities) {
    if (!isRideSport(a.sport)) continue;
    const power = a.streams?.power;
    if (power && power.length > 0) {
      for (const watts of power) if (watts > 0) add(zones, powerZone(watts / ftp).index, 1);
      continue;
    }
    const steps = hasHeartRate(a) ? undefined : plannedSteps(a);
    if (steps) {
      for (const s of steps) add(zones, powerZone(target(s)).index, s.durationSec);
      continue;
    }
    const np = a.normalizedPower ?? a.avgPower;
    if (np !== undefined && np > 0) add(zones, powerZone(np / ftp).index, a.movingSec ?? a.durationSec);
  }
  return zones;
}

export function heartRateZoneIndex(fraction: number): number {
  let index = 1;
  for (const z of HEART_RATE_ZONES) if (fraction >= z.lower) index = z.index;
  return index;
}

/** Seconds per heart-rate zone (1–5) of a stream. */
export function timeInHeartRateZonesOfStream(heartRate: Iterable<number>, thresholdHR: number): ZoneSeconds {
  if (!(thresholdHR > 0)) return {};
  const zones: ZoneSeconds = {};
  for (const bpm of heartRate) if (bpm > 0) add(zones, heartRateZoneIndex(bpm / thresholdHR), 1);
  return zones;
}

/** Seconds per heart-rate zone (1–5): the stream second by second, else the moving time in the zone of the average. */
export function timeInHeartRateZones(activities: readonly Activity[], thresholdHR: number): ZoneSeconds {
  if (!(thresholdHR > 0)) return {};
  const zones: ZoneSeconds = {};
  for (const a of activities) {
    if (!isRideSport(a.sport)) continue;
    const heart = a.streams?.heartRate;
    if (heart && heart.some((b) => b > 0)) {
      for (const [z, s] of Object.entries(timeInHeartRateZonesOfStream(heart, thresholdHR))) add(zones, Number(z), s);
    } else if (a.avgHeartRate !== undefined && a.avgHeartRate > 0) {
      add(zones, heartRateZoneIndex(a.avgHeartRate / thresholdHR), a.movingSec ?? a.durationSec);
    }
  }
  return zones;
}

/** Seconds per power zone (1–7) of a power stream. */
export function timeInZonesOfStream(power: Iterable<number>, ftp: number): ZoneSeconds {
  if (!(ftp > 0)) return {};
  const zones: ZoneSeconds = {};
  for (const watts of power) if (watts > 0) add(zones, powerZone(watts / ftp).index, 1);
  return zones;
}

/** Change in fitness over `days`; within ±2 points is holding. */
export function fitnessTrend(points: readonly FitnessPoint[], days = 28): FitnessTrend | undefined {
  if (points.length <= days) return undefined;
  const change = points[points.length - 1]!.fitness - points[points.length - 1 - days]!.fitness;
  return { direction: change > 2 ? "improving" : change < -2 ? "dropping" : "holding", change };
}

export const RECORD_DURATIONS = [5, 60, 300, 1200, 3600];

/** Durations where the best since `since` beats every earlier ride; needs earlier history to compare with. */
export function powerRecords(activities: readonly Activity[], since: Instant): PowerRecord[] {
  const recent = curveSince(activities, since);
  const before = mergeCurves(activities.filter((a) => a.startDate < since && a.meanMax).map((a) => a.meanMax!));
  const out: PowerRecord[] = [];
  for (const seconds of RECORD_DURATIONS) {
    const watts = recent[String(seconds)];
    const previous = before[String(seconds)];
    if (watts !== undefined && previous !== undefined && watts > previous) out.push({ seconds, watts, previous });
  }
  return out;
}

/** Finished weeks in a row, counting back from last week, that reached at least 75% of their planned load. */
export function planStreak(weeks: readonly { planned: number; done: number }[]): number {
  let n = 0;
  for (let i = weeks.length - 1; i >= 0; i--) {
    const w = weeks[i]!;
    if (!(w.planned > 0 && w.done >= w.planned * 0.75)) break;
    n++;
  }
  return n;
}
