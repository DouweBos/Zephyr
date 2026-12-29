// Training stress for one activity (spec/engine/training-load.md), ported from TrainingLoad.swift: power first, heart
// rate when there's no power, duration as a last resort.
import type { EngineContext } from "../core/context";
import type { Activity, AthleteProfile } from "../core/models";
import { isRideSport } from "../core/models";
import { CONVENTIONAL_RPE, strengthLogLoad } from "../library/strength";
import { meanMax } from "./powerCurve";

export type LoadMethod = "power" | "heartRate" | "strength" | "estimate";

/** 30-second rolling average to the fourth power, averaged, fourth root (Coggan's normalized power). */
export function normalizedPower(power: readonly number[]): number | undefined {
  if (power.length < 30) {
    if (power.length === 0) return undefined;
    let total = 0;
    for (const p of power) total += p;
    return total / power.length;
  }
  let window = 0;
  for (let i = 0; i < 30; i++) window += power[i]!;
  let sum = Math.pow(window / 30, 4);
  for (let i = 30; i < power.length; i++) {
    window += power[i]! - power[i - 30]!;
    sum += Math.pow(window / 30, 4);
  }
  return Math.pow(sum / (power.length - 29), 0.25);
}

export function powerTSS(durationSec: number, np: number, ftp: number): number {
  if (!(ftp > 0)) return 0;
  const intensity = np / ftp;
  return ((durationSec * np * intensity) / (ftp * 3600)) * 100;
}

/** hrTSS: time-weighted (HR / threshold HR)² per hour, the heart-rate analogue of power TSS. */
export function heartRateTSS(heartRate: readonly number[], thresholdHR: number): number {
  if (!(thresholdHR > 0) || heartRate.length === 0) return 0;
  let sum = 0;
  for (const hr of heartRate) sum += Math.pow(Math.min(hr / thresholdHR, 1.15), 2);
  return (sum / 3600) * 100;
}

export function heartRateTSSFromAverage(durationSec: number, averageHR: number, thresholdHR: number): number {
  if (!(thresholdHR > 0)) return 0;
  // Averages hide spikes; a small uplift keeps steady and variable rides comparable.
  const intensity = Math.min(averageHR / thresholdHR, 1.1) * 1.03;
  return (durationSec / 3600) * intensity * intensity * 100;
}

/** Lactate threshold heart rate, estimated from max HR when there's nothing better. */
export function thresholdHeartRate(profile: Pick<AthleteProfile, "thresholdHeartRateOverride" | "maxHeartRate">): number {
  return profile.thresholdHeartRateOverride ?? profile.maxHeartRate * 0.9;
}

/** Fills in an activity's TSS (and NP, average power and mean-max from streams) for the rider's FTP. */
export function scoreActivity(
  ctx: EngineContext,
  input: Activity,
  ftp: number,
  profile: AthleteProfile,
): { activity: Activity; method: LoadMethod } {
  const activity: Activity = { ...input };
  const power = activity.streams?.power;
  if (power && power.length > 0) {
    if (activity.normalizedPower === undefined) activity.normalizedPower = normalizedPower(power);
    if (activity.avgPower === undefined) {
      let total = 0;
      for (const p of power) total += p;
      activity.avgPower = total / power.length;
    }
    if (activity.meanMax === undefined) activity.meanMax = meanMax(power);
  }
  if (activity.strength) {
    const template = ctx.lib.strengthSession(activity.strength.templateID);
    activity.tss = strengthLogLoad(activity.strength, template, profile.rpeCalibration ?? CONVENTIONAL_RPE);
    return { activity, method: "strength" };
  }
  const np = activity.normalizedPower ?? activity.avgPower;
  if (np !== undefined && np > 0) {
    activity.tss = powerTSS(activity.movingSec ?? activity.durationSec, np, ftp);
    return { activity, method: "power" };
  }
  const hr = activity.streams?.heartRate;
  if (hr && hr.length > 0) {
    activity.tss = heartRateTSS(hr, thresholdHeartRate(profile));
    return { activity, method: "heartRate" };
  }
  if (activity.avgHeartRate !== undefined && activity.avgHeartRate > 0) {
    activity.tss = heartRateTSSFromAverage(activity.durationSec, activity.avgHeartRate, thresholdHeartRate(profile));
    return { activity, method: "heartRate" };
  }
  // Nothing measured: an easy-endurance guess per hour.
  activity.tss = (activity.durationSec / 3600) * (isRideSport(activity.sport) ? 50 : 35);
  return { activity, method: "estimate" };
}
