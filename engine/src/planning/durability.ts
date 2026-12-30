// Sizes the aerobic durability test's work before its tired effort to the rider (DurabilityWork.swift,
// spec/engine/fitness-tests.md): the power profile only drops after about 10 kJ/kg.
import type { EngineContext } from "../core/context";
import type { AthleteProfile, WorkoutTemplate } from "../core/models";
import { durationMinutes, stepsFor } from "../library/workout";

/** The prior work the test aims for, per kilogram. */
export const DURABILITY_TARGET: [number, number] = [10, 15];
const ASSUMED_WATTS_PER_KG = 3;

/** Work before the last all-out effort, in kJ/kg, ridden at the targets. */
export function priorWork(template: WorkoutTemplate, ftp: number, weightKg: number): number {
  const steps = stepsFor(template, "indoor");
  let last = -1;
  for (let i = steps.length - 1; i >= 0; i--) if (steps[i]!.allOut) { last = i; break; }
  if (!(weightKg > 0) || last < 0) return 0;
  let joules = 0;
  for (let i = 0; i < last; i++) {
    const s = steps[i]!;
    joules = joules + ((s.durationSec * (s.powerLow + s.powerHigh)) / 2) * ftp;
  }
  return joules / 1000 / weightKg;
}

/** The length whose prior work sits closest to the middle of the target, among those that fit `max` minutes. */
export function durabilityTemplate(ctx: EngineContext, profile: AthleteProfile, max: number): WorkoutTemplate | undefined {
  const ftp = profile.ftpOverride ?? ASSUMED_WATTS_PER_KG * profile.weightKg;
  const middle = (DURABILITY_TARGET[0] + DURABILITY_TARGET[1]) / 2;
  const distance = (t: WorkoutTemplate) => Math.abs(priorWork(t, ftp, profile.weightKg) - middle);
  const candidates = ctx.lib
    .templates("test")
    .filter((t) => t.test === "aerobicDurability")
    .flatMap((t) => ctx.lib.lengths(t.family))
    .filter((t) => durationMinutes(t) <= max);
  let best: WorkoutTemplate | undefined;
  for (const t of candidates) if (best === undefined || distance(t) < distance(best)) best = t;
  return best;
}
