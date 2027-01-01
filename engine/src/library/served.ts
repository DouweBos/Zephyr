// Workouts as the server hands them to every client: each variant's steps already expanded, with its length, load,
// zones, folded blocks and main efforts, so no app, browser or ride parses notation or scores a workout itself.
import type {
  FitnessTest,
  RideVariant,
  StepKind,
  StrengthSessionTemplate,
  WorkoutCategory,
  WorkoutCue,
  WorkoutStep,
  WorkoutTemplate,
} from "../core/models";
import { POWER_ZONES } from "../metrics/zones";
import { breakdown, HEART_RATE_BY_ZONE, RPE_BY_ZONE } from "./breakdown";
import { blockFromStep, blocksNotation } from "./blocks";
import { kindTitle } from "./classify";
import type { Library } from "./library";
import { templateZoneSeconds } from "./preview";
import { estimatedTSS, strengthMinutes } from "./strength";
import { durationSec, intensityFactor, offersMaxSustainableEffort, peakTarget, ridesByFeel, stepsFor } from "./workout";

/** A step as served: defaults left out, its power zone, and whether the rider may ride it by feel. */
export interface ServedStep {
  kind: StepKind;
  durationSec: number;
  powerLow: number;
  powerHigh: number;
  cadence?: number;
  allOut?: true;
  freeRide?: true;
  maxSustainable?: true;
  cues?: WorkoutCue[];
  /** Power zone, 1–7: what the breakdown and the profile colour it by. */
  zone: number;
  /** A VO2max rep the rider can choose to ride at maximal sustainable effort. */
  byFeel?: true;
}

export interface ServedVariant {
  steps: ServedStep[];
  durationSec: number;
  intensityFactor: number;
  tss: number;
  /** Seconds in each power zone, Z1 to Z7. */
  zoneSeconds: number[];
  /** The steps in order with back-to-back repeats folded: `[repeats, steps in the pattern]`. */
  blocks: [number, number][];
  /** The work the session is about, at most four: `[repeats, index of its step]`. */
  efforts: [number, number][];
}

export interface ServedWorkout {
  id: string;
  name: string;
  category: WorkoutCategory;
  /** The category, with a short-rep set's work-to-rest pattern. */
  kindTitle: string;
  summary: string;
  family: string;
  test?: FitnessTest;
  isLongRide: boolean;
  /** As the builder reads it back to copy or edit. */
  notation: string;
  peakTarget: number;
  offersMaxSustainableEffort: boolean;
  indoor: ServedVariant;
  outdoor: ServedVariant;
}

/** A power zone with how it should feel: Borg CR10 and the share of threshold heart rate, none above VO2max. */
export interface ServedZone {
  index: number;
  name: string;
  lower: number;
  upper?: number;
  rpe: [number, number];
  heartRate?: [number, number];
}

export const SERVED_ZONES: readonly ServedZone[] = POWER_ZONES.map((z, i) => {
  const out: ServedZone = { ...z, rpe: RPE_BY_ZONE[i]! };
  const hr = HEART_RATE_BY_ZONE[i];
  if (hr) out.heartRate = hr;
  return out;
});

function servedStep(step: WorkoutStep, zone: number, byFeel: boolean): ServedStep {
  const out: ServedStep = { kind: step.kind, durationSec: step.durationSec, powerLow: step.powerLow, powerHigh: step.powerHigh, zone };
  if (step.cadence !== undefined) out.cadence = step.cadence;
  if (step.allOut) out.allOut = true;
  if (step.freeRide) out.freeRide = true;
  if (step.maxSustainable) out.maxSustainable = true;
  if (step.cues.length > 0) out.cues = step.cues;
  if (byFeel) out.byFeel = true;
  return out;
}

/** Most lines the main efforts list. */
const MAX_EFFORTS = 4;

function servedVariant(template: WorkoutTemplate, variant: RideVariant, offersByFeel: boolean): ServedVariant {
  const steps = stepsFor(template, variant);
  const blocks = breakdown(steps);
  const zones = blocks.flatMap((b) => Array.from({ length: b.repeats }, () => b.steps.map((s) => s.zone.index))).flat();
  const folded: [number, number][] = [];
  const efforts: [number, number][] = [];
  let index = 0;
  for (const block of blocks) {
    folded.push([block.repeats, block.steps.length]);
    const work = block.steps.findIndex((s) => s.kind === "interval" || (s.kind === "steady" && s.zone.index >= 3));
    if (work >= 0 && efforts.length < MAX_EFFORTS) efforts.push([block.repeats, index + work]);
    index += block.repeats * block.steps.length;
  }
  const seconds = durationSec(template, variant);
  const intensity = intensityFactor(template, variant);
  return {
    steps: steps.map((s, i) => servedStep(s, zones[i]!, offersByFeel && ridesByFeel(s))),
    durationSec: seconds,
    intensityFactor: intensity,
    // tss()'s formula, without scoring the steps a second time.
    tss: (seconds / 3600) * intensity * intensity * 100,
    zoneSeconds: templateZoneSeconds(template, variant),
    blocks: folded,
    efforts,
  };
}

/** One workout, both variants expanded. `notation` is the catalog's own, or written back from the steps for a length. */
export function servedWorkout(template: WorkoutTemplate, notation?: string): ServedWorkout {
  const offers = offersMaxSustainableEffort(template);
  const out: ServedWorkout = {
    id: template.id,
    name: template.name,
    category: template.category,
    kindTitle: kindTitle(template),
    summary: template.summary,
    family: template.family,
    isLongRide: template.isLongRide,
    notation: notation ?? blocksNotation(template.steps.map(blockFromStep)),
    peakTarget: peakTarget(template),
    offersMaxSustainableEffort: offers,
    indoor: servedVariant(template, "indoor", offers),
    outdoor: servedVariant(template, "outdoor", offers),
  };
  if (template.test !== undefined) out.test = template.test;
  return out;
}

export interface ServedCatalog {
  version: string;
  /** Every workout at every length. */
  workouts: ServedWorkout[];
  /** One workout per family, the length closest to an hour, in library order. */
  families: string[];
  exercises: Library["catalog"]["exercises"];
  strengthSessions: ServedStrengthSession[];
  zones: readonly ServedZone[];
}

/** A strength session with its length and load worked out, so no client scores it. */
export type ServedStrengthSession = StrengthSessionTemplate & { durationMinutes: number; tss: number };

export function servedStrengthSession(template: StrengthSessionTemplate): ServedStrengthSession {
  return { ...template, durationMinutes: strengthMinutes(template), tss: estimatedTSS(template) };
}

/** `GET /api/catalog`: the library with every workout expanded. */
export function servedCatalog(lib: Library): ServedCatalog {
  const notation = new Map(lib.catalog.workouts.map((w) => [w.id, w.notation]));
  return {
    version: lib.version,
    workouts: lib.all.map((t) => servedWorkout(t, notation.get(t.id))),
    families: lib.families.map((t) => t.id),
    exercises: lib.catalog.exercises,
    strengthSessions: lib.catalog.strengthSessions.map(servedStrengthSession),
    zones: SERVED_ZONES,
  };
}
