// A workout as the rider reads it before riding: repeats folded, each step with its zone, effort, watts and heart
// rate (WorkoutBreakdown.swift).
import type { RideVariant, StepKind, WorkoutCue, WorkoutStep, WorkoutTemplate } from "../core/models";
import { round } from "../core/swift";
import { powerZone, type Zone } from "../metrics/zones";
import { isRamp, target } from "./notation";
import { stepsFor } from "./workout";

export interface BreakdownStep {
  kind: StepKind;
  durationSec: number;
  powerLow: number;
  powerHigh: number;
  cadence?: number;
  allOut: boolean;
  freeRide: boolean;
  cues: WorkoutCue[];
  zone: Zone;
  /** Borg CR10. */
  rpe: [number, number];
  /** Fraction of threshold heart rate; nil where heart rate lags too much to steer by. */
  heartRate?: [number, number];
}

export interface BreakdownBlock {
  repeats: number;
  steps: BreakdownStep[];
}

/** RPE per Coggan power zone, Z1 to Z7. */
export const RPE_BY_ZONE: readonly [number, number][] = [
  [1, 2],
  [3, 4],
  [5, 6],
  [7, 7],
  [8, 9],
  [9, 10],
  [10, 10],
];

/** Heart rate per power zone as Friel's threshold-HR bands; none above VO2max. */
export const HEART_RATE_BY_ZONE: readonly ([number, number] | undefined)[] = [
  [0.65, 0.81],
  [0.81, 0.89],
  [0.9, 0.93],
  [0.94, 0.99],
  [1.0, 1.06],
  undefined,
  undefined,
];

export function stepWatts(step: BreakdownStep, ftp: number): [number, number] | undefined {
  if (step.allOut || step.freeRide) return undefined;
  return [round(Math.min(step.powerLow, step.powerHigh) * ftp), round(Math.max(step.powerLow, step.powerHigh) * ftp)];
}

export function stepBeats(step: BreakdownStep, threshold: number): [number, number] | undefined {
  return step.heartRate ? [round(step.heartRate[0] * threshold), round(step.heartRate[1] * threshold)] : undefined;
}

export function blockDurationSec(block: BreakdownBlock): number {
  let s = 0;
  for (const step of block.steps) s += step.durationSec;
  return block.repeats * s;
}

function describe(step: WorkoutStep): BreakdownStep {
  const fraction = step.allOut ? 2.0 : isRamp(step) ? Math.max(step.powerLow, step.powerHigh) : target(step);
  const zone = powerZone(fraction);
  const out: BreakdownStep = {
    kind: step.kind,
    durationSec: step.durationSec,
    powerLow: step.powerLow,
    powerHigh: step.powerHigh,
    allOut: step.allOut,
    freeRide: step.freeRide,
    cues: step.cues,
    zone,
    rpe: RPE_BY_ZONE[zone.index - 1]!,
  };
  if (step.cadence !== undefined) out.cadence = step.cadence;
  const hr = HEART_RATE_BY_ZONE[zone.index - 1];
  if (hr) out.heartRate = hr;
  return out;
}

const sameStep = (a: BreakdownStep, b: BreakdownStep): boolean =>
  a.kind === b.kind &&
  a.durationSec === b.durationSec &&
  a.powerLow === b.powerLow &&
  a.powerHigh === b.powerHigh &&
  a.cadence === b.cadence &&
  a.allOut === b.allOut &&
  a.freeRide === b.freeRide &&
  a.zone.index === b.zone.index &&
  a.cues.length === b.cues.length &&
  a.cues.every((c, i) => c.offsetSec === b.cues[i]!.offsetSec && c.text === b.cues[i]!.text);

/** Folds back-to-back repeats of a 1–3 step pattern into one block, so "on, off, on, off, on, off" reads "3 ×". */
export function fold(steps: readonly BreakdownStep[]): BreakdownBlock[] {
  const blocks: BreakdownBlock[] = [];
  let i = 0;
  const equal = (start: number, other: number, length: number) => {
    for (let k = 0; k < length; k++) if (!sameStep(steps[start + k]!, steps[other + k]!)) return false;
    return true;
  };
  while (i < steps.length) {
    let best = { length: 1, repeats: 1 };
    for (let length = 1; length <= 3; length++) {
      if (i + length * 2 > steps.length) continue;
      let repeats = 1;
      while (i + (repeats + 1) * length <= steps.length && equal(i, i + repeats * length, length)) repeats += 1;
      if (repeats > 1 && repeats * length > best.length * best.repeats) best = { length, repeats };
    }
    blocks.push({ repeats: best.repeats, steps: steps.slice(i, i + best.length) });
    i += best.length * best.repeats;
  }
  return blocks;
}

export function breakdown(steps: readonly WorkoutStep[]): BreakdownBlock[] {
  return fold(steps.map(describe));
}

export function templateBreakdown(template: WorkoutTemplate, variant: RideVariant = "indoor"): BreakdownBlock[] {
  return breakdown(stepsFor(template, variant));
}
