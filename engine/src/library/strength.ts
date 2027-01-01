// Strength sessions' length and load (spec/engine/strength-load.md), ported from Strength.swift and RPECalibration.swift.
import type { StrengthLog, StrengthPhase, StrengthSessionTemplate } from "../core/models";
import { round, sortedBy } from "../core/swift";
import type { Library } from "./library";

/** TSS per hour = 100 × scale × (RPE / 10)^exponent, fitted from the rider's rated rides. */
export interface RPECalibration {
  scale: number;
  exponent: number;
  rides: number;
}

/** Before calibration: an hour at RPE 10 equals an hour at FTP. */
export const CONVENTIONAL_RPE: RPECalibration = { scale: 1, exponent: 2, rides: 0 };

export function tssPerHour(calibration: RPECalibration, rpe: number): number {
  return 100 * calibration.scale * Math.pow(Math.min(Math.max(rpe, 1), 10) / 10, calibration.exponent);
}

/** Work plus rest, with ~3 s a rep and a 10-minute warm-up. */
export function strengthMinutes(template: StrengthSessionTemplate): number {
  let seconds = 0;
  for (const item of template.exercises) {
    const work = item.isTimed ? item.reps : item.reps * 3;
    seconds += item.sets * (work + item.restSec);
  }
  return 10 + round(seconds / 60);
}

export function averageRPE(template: StrengthSessionTemplate): number {
  if (template.exercises.length === 0) return 0;
  let sets = 0;
  for (const e of template.exercises) sets += e.sets;
  let total = 0;
  for (const e of template.exercises) total += e.rpe * e.sets;
  return total / Math.max(sets, 1);
}

/** Session-RPE scaled to TSS, until the rider's own rides calibrate it. */
export function strengthLoad(minutes: number, rpe: number, calibration: RPECalibration = CONVENTIONAL_RPE): number {
  return (minutes / 60) * tssPerHour(calibration, rpe);
}

export function estimatedTSS(template: StrengthSessionTemplate): number {
  return strengthLoad(strengthMinutes(template), averageRPE(template));
}

/** From a log: the session RPE, else the average set RPE, else the prescribed one, scaled by the sets done. */
export function strengthLogLoad(
  log: StrengthLog,
  template: StrengthSessionTemplate | undefined,
  calibration: RPECalibration = CONVENTIONAL_RPE,
): number {
  const sets = log.exercises.flatMap((e) => e.sets).filter((s) => s.completed);
  if (sets.length === 0) return 0;
  const rated = sets.map((s) => s.rpe).filter((r): r is number => r !== undefined);
  let ratedSum = 0;
  for (const r of rated) ratedSum += r;
  const rpe =
    log.sessionRPE ?? (rated.length === 0 ? (template ? averageRPE(template) : 7) : ratedSum / rated.length);
  let plannedSets = sets.length;
  if (template) {
    plannedSets = 0;
    for (const e of template.exercises) plannedSets += e.sets;
  }
  const completion = Math.min(sets.length / Math.max(plannedSets, 1), 1.2);
  return strengthLoad(log.durationMinutes, rpe, calibration) * Math.max(completion, 0.3);
}

/** The whole-body session whose load is closest to `tss`, for weather swaps that should keep the week's load. */
export function closestStrength(lib: Library, tss: number, preferring: StrengthPhase): StrengthSessionTemplate | undefined {
  const pool = lib.strengthSessions.filter(
    (s) => s.phase !== "mobility" && s.focus === "wholeBody" && !(s.novice ?? false) && s.equipment === undefined,
  );
  const score = (s: StrengthSessionTemplate) => Math.abs(estimatedTSS(s) - tss) - (s.phase === preferring ? 5 : 0);
  return sortedBy(pool, (a, b) => score(a) < score(b))[0];
}
