// A draft from the builder as the rider sees it before saving: its kind, length, load and the time it spends in each
// zone. Backs `POST /api/workouts/preview`.
import type { RideVariant, WorkoutCategory, WorkoutStep, WorkoutTemplate } from "../core/models";
import { POWER_ZONES, powerZone } from "../metrics/zones";
import { type CustomWorkout, customTemplate, kindTitle } from "./classify";
import { blocksFromNotation, type WorkoutBlock } from "./blocks";
import { type ServedWorkout, servedWorkout } from "./served";
import { isRamp, target } from "./notation";
import { durationSec, intensityFactor, peakTarget, stepsFor, tss } from "./workout";

/** Seconds in each power zone, Z1 to Z7 (CustomSwap.swift's `zoneSeconds`): ramps in 10 s slices at their middle. */
export function templateZoneSeconds(template: WorkoutTemplate, variant: RideVariant = "indoor"): number[] {
  const seconds = POWER_ZONES.map(() => 0);
  for (const step of stepsFor(template, variant)) {
    if (!isRamp(step)) {
      seconds[powerZone(step.allOut ? 2.0 : target(step)).index - 1]! += step.durationSec;
      continue;
    }
    let t = 0;
    while (t < step.durationSec) {
      const dt = Math.min(10, step.durationSec - t);
      const fraction = step.powerLow + ((step.powerHigh - step.powerLow) * (t + dt / 2)) / step.durationSec;
      seconds[powerZone(fraction).index - 1]! += dt;
      t += dt;
    }
  }
  return seconds;
}

export interface WorkoutPreview {
  template: WorkoutTemplate;
  category: WorkoutCategory;
  kindTitle: string;
  durationSec: number;
  intensityFactor: number;
  tss: number;
  peakTarget: number;
  zoneSeconds: number[];
  /** As ridden in the variant: what the profile chart draws. */
  steps: WorkoutStep[];
  /** The notation the draft saves as. */
  notation: string;
  /** The notation read back into the builder's blocks. */
  blocks: WorkoutBlock[];
  /** Both variants expanded, as the library and the ride take it. */
  workout: ServedWorkout;
}

/** Undefined when the notation doesn't parse or has no steps. */
export function previewWorkout(workout: CustomWorkout, variant: RideVariant = "indoor"): WorkoutPreview | undefined {
  const template = customTemplate(workout);
  if (!template) return undefined;
  return {
    template,
    category: template.category,
    kindTitle: kindTitle(template),
    durationSec: durationSec(template, variant),
    intensityFactor: intensityFactor(template, variant),
    tss: tss(template, variant),
    peakTarget: peakTarget(template),
    zoneSeconds: templateZoneSeconds(template, variant),
    steps: stepsFor(template, variant),
    notation: workout.notation,
    blocks: blocksFromNotation(workout.notation),
    workout: servedWorkout(template, workout.notation),
  };
}
