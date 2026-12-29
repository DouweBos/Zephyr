// A workout's variants, length, load and lengths, ported from Workout.swift and WorkoutLength.swift.
import type { RideVariant, WorkoutStep, WorkoutTemplate } from "../core/models";
import { idiv, int, maxOf } from "../core/swift";
import { isRamp, makeStep, target } from "./notation";

export const CUSTOM_PREFIX = "custom-";

/** The rider's own workout from the builder, not the catalog's. */
export const isCustomId = (id: string): boolean => id.startsWith(CUSTOM_PREFIX);

export function makeTemplate(
  t: Omit<WorkoutTemplate, "family" | "isLongRide"> & { family?: string; isLongRide?: boolean },
): WorkoutTemplate {
  const template: WorkoutTemplate = {
    id: t.id,
    name: t.name,
    category: t.category,
    summary: t.summary,
    steps: t.steps,
    family: t.family ?? t.id,
    isLongRide: t.isLongRide ?? false,
  };
  if (t.test !== undefined) template.test = t.test;
  return template;
}

/**
 * Indoor endurance is denser than outdoor (no coasting), so long steady blocks are trimmed by a quarter; a custom
 * workout is ridden as the rider wrote it. Outdoors every steady block gets a ±3% band.
 */
export function stepsFor(template: WorkoutTemplate, variant: RideVariant): WorkoutStep[] {
  if (variant === "indoor") {
    if ((template.category !== "endurance" && template.category !== "recovery") || isCustomId(template.id)) {
      return template.steps;
    }
    return template.steps.map((step) => {
      if (step.kind !== "steady" || step.durationSec < 20 * 60) return step;
      return { ...step, durationSec: Math.max(15 * 60, int(Math.floor((step.durationSec * 0.75) / 60)) * 60) };
    });
  }
  return template.steps.map((step) => {
    if (isRamp(step) || step.powerLow !== step.powerHigh) return step;
    return { ...step, powerLow: step.powerLow - 0.03, powerHigh: step.powerHigh + 0.03 };
  });
}

export function durationSec(template: WorkoutTemplate, variant: RideVariant = "outdoor"): number {
  let total = 0;
  for (const step of stepsFor(template, variant)) total += step.durationSec;
  return total;
}

export function durationMinutes(template: WorkoutTemplate, variant: RideVariant = "outdoor"): number {
  return idiv(durationSec(template, variant), 60);
}

/** Sprint efforts are under the 30 s NP window and far above threshold. */
const SPRINT_SECONDS = 30;
const SPRINT_TARGET = 1.5;

export function isSprintHeavy(steps: readonly WorkoutStep[]): boolean {
  return steps.some((s) => s.durationSec < SPRINT_SECONDS && target(s) >= SPRINT_TARGET);
}

/** NP's way: targets second by second (ramps interpolated), a 30 s rolling mean, then the fourth-power mean. */
export function smoothedIntensity(steps: readonly WorkoutStep[]): number {
  const series: number[] = [];
  for (const step of steps) {
    const n = step.durationSec;
    for (let i = 0; i < n; i++) {
      series.push(
        isRamp(step) && n > 1 ? step.powerLow + ((step.powerHigh - step.powerLow) * i) / (n - 1) : target(step),
      );
    }
  }
  const window = SPRINT_SECONDS;
  if (series.length < window) {
    let s = 0;
    for (const v of series) s += Math.pow(v, 4);
    return Math.pow(s / Math.max(series.length, 1), 0.25);
  }
  let sum = 0;
  for (let i = 0; i < window; i++) sum += series[i]!;
  let fourth = Math.pow(sum / window, 4);
  for (let i = window; i < series.length; i++) {
    sum += series[i]! - series[i - window]!;
    fourth += Math.pow(sum / window, 4);
  }
  return Math.pow(fourth / (series.length - window + 1), 0.25);
}

/** Normalized-power intensity factor of a perfect execution; sprint-heavy sessions are smoothed over 30 s first. */
export function intensityFactor(template: WorkoutTemplate, variant: RideVariant = "outdoor"): number {
  const steps = stepsFor(template, variant);
  let total = 0;
  for (const s of steps) total += s.durationSec;
  if (total <= 0) return 0;
  if (isSprintHeavy(steps)) return smoothedIntensity(steps);
  let fourth = 0;
  for (const s of steps) fourth += Math.pow(target(s), 4) * s.durationSec;
  return Math.pow(fourth / total, 0.25);
}

export function tss(template: WorkoutTemplate, variant: RideVariant = "outdoor"): number {
  const intensity = intensityFactor(template, variant);
  return (durationSec(template, variant) / 3600) * intensity * intensity * 100;
}

/** Peak target as a fraction of FTP, for the session card's intensity bar. */
export function peakTarget(template: WorkoutTemplate): number {
  return maxOf(template.steps.map((s) => s.powerHigh)) ?? 0;
}

/** Lengths the library offers besides a workout's own, in minutes. */
export const LENGTHS = [30, 45, 60, 75, 90, 120, 150, 180, 240];

/** The core set padded with endurance (a quarter before it, the rest after) or with a trimmed warm-up and cool-down. */
export function resized(template: WorkoutTemplate, minutes: number): WorkoutTemplate | undefined {
  const { steps } = template;
  const first = steps[0];
  const last = steps[steps.length - 1];
  if (template.test !== undefined || template.isLongRide || !first || first.kind !== "warmup" || !last || last.kind !== "cooldown") {
    return undefined;
  }
  const core = steps.slice(1, -1);
  let coreSec = 0;
  for (const s of core) coreSec += s.durationSec;
  const short = minutes <= 45;
  const warm = short ? Math.min(first.durationSec, 600) : first.durationSec;
  const cool = short ? Math.min(last.durationSec, 300) : last.durationSec;
  const filler = minutes * 60 - coreSec - warm - cool;
  if (filler < 0) return undefined;
  const before = filler >= 20 * 60 ? Math.min(20 * 60, idiv(idiv(filler, 4), 60) * 60) : 0;
  const after = filler - before;
  const out: WorkoutStep[] = [makeStep("warmup", warm, first.powerLow, first.powerHigh)];
  if (before > 0) out.push(makeStep("steady", before, 0.65));
  out.push(...core);
  if (after > 0) out.push(makeStep("steady", after, 0.65));
  out.push(makeStep("cooldown", cool, last.powerLow, last.powerHigh));
  return makeTemplate({
    id: `${template.family}-${minutes}m`,
    name: template.name,
    category: template.category,
    summary: template.summary,
    steps: out,
    family: template.family,
  });
}

/** Every other length of this workout that fits its core set; ones too dense to ride (IF ≥ 1.1) keep their written lengths. */
export function otherLengths(template: WorkoutTemplate): WorkoutTemplate[] {
  const own = durationMinutes(template);
  return LENGTHS.filter((m) => Math.abs(m - own) >= 10)
    .map((m) => resized(template, m))
    .filter((t): t is WorkoutTemplate => t !== undefined && intensityFactor(t) < 1.1);
}

/** VO2max reps from this target up, and at least this long, can be ridden at maximal sustainable effort. */
export const MAX_SUSTAINABLE_TARGET = 1.05;
export const MAX_SUSTAINABLE_MINIMUM_SECONDS = 30;

export function ridesByFeel(step: WorkoutStep): boolean {
  return (
    !isRamp(step) &&
    !step.allOut &&
    !step.freeRide &&
    target(step) >= MAX_SUSTAINABLE_TARGET &&
    step.durationSec >= MAX_SUSTAINABLE_MINIMUM_SECONDS
  );
}

/** A VO2max session (not a test) with at least one rep that can be ridden by feel. */
export function offersMaxSustainableEffort(template: WorkoutTemplate): boolean {
  return (
    template.category === "vo2max" &&
    template.test === undefined &&
    !isCustomId(template.id) &&
    template.steps.some(ridesByFeel)
  );
}

/** The same session with its VO2max reps at maximal sustainable effort; everything else as written. */
export function atMaxSustainableEffort(template: WorkoutTemplate): WorkoutTemplate {
  if (!offersMaxSustainableEffort(template)) return template;
  return { ...template, steps: template.steps.map((s) => (ridesByFeel(s) ? { ...s, maxSustainable: true } : s)) };
}

/** The session as this rider rides it: VO2max reps by feel when they chose that for its family. */
export function asRidden(profile: { maxSustainableFamilies?: string[] }, template: WorkoutTemplate): WorkoutTemplate {
  return offersMaxSustainableEffort(template) && (profile.maxSustainableFamilies ?? []).includes(template.family)
    ? atMaxSustainableEffort(template)
    : template;
}

/** Kept per family, so every length of the session and every replan keeps the choice. */
export function withMaxSustainableEffort<P extends { maxSustainableFamilies?: string[] }>(profile: P, on: boolean, family: string): P {
  const families = new Set(profile.maxSustainableFamilies ?? []);
  if (on) families.add(family);
  else families.delete(family);
  const next = { ...profile };
  if (families.size === 0) delete next.maxSustainableFamilies;
  else next.maxSustainableFamilies = [...families].sort();
  return next;
}
