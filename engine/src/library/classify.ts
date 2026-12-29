// Naming a workout by its hardest intensity and its short-rep sets (spec/engine/custom-workouts.md), ported from
// CustomWorkout.swift and ShortReps.swift.
import { CATEGORY_TITLES, type WorkoutCategory, type WorkoutStep, type WorkoutTemplate } from "../core/models";
import { isRamp, isWarmupOrCooldown, makeStep, parseNotation, target } from "./notation";
import { CUSTOM_PREFIX, intensityFactor, makeTemplate } from "./workout";

/** A set of short hard reps with rests no longer than the work (30/30, 40/20, 30/15). */
export interface ShortReps {
  work: WorkoutStep[];
  restSec: number;
}

export const SHORT_REPS = { maxWorkSec: 60, workLow: 1.06, workHigh: 1.5, maxRestTarget: 0.76, minReps: 3 };

export function workSec(run: ShortReps): number {
  let s = 0;
  for (const w of run.work) s += w.durationSec;
  return s;
}

/** The work-to-rest pattern in seconds, as riders say it: "30/30". */
export function shortRepsPattern(run: ShortReps): string {
  return `${run.work[0]?.durationSec ?? 0}/${run.restSec}`;
}

function isWork(step: WorkoutStep): boolean {
  const t = target(step);
  return (
    !isRamp(step) &&
    !step.allOut &&
    !step.freeRide &&
    step.durationSec <= SHORT_REPS.maxWorkSec &&
    t >= SHORT_REPS.workLow &&
    t < SHORT_REPS.workHigh
  );
}

function isRest(step: WorkoutStep, work: WorkoutStep): boolean {
  return !isRamp(step) && !step.allOut && step.durationSec <= work.durationSec && target(step) < SHORT_REPS.maxRestTarget;
}

/** Every run of short reps in riding order: work steps alternating with rests, the last rep's rest optional. */
export function findShortReps(steps: readonly WorkoutStep[]): ShortReps[] {
  const runs: ShortReps[] = [];
  let index = 0;
  while (index < steps.length) {
    const work: WorkoutStep[] = [];
    let rest = 0;
    let cursor = index;
    while (cursor < steps.length && isWork(steps[cursor]!)) {
      const next = cursor + 1 < steps.length ? steps[cursor + 1] : undefined;
      work.push(steps[cursor]!);
      if (!next || !isRest(next, steps[cursor]!)) {
        cursor += 1;
        break;
      }
      rest = Math.max(rest, next.durationSec);
      cursor += 2;
    }
    if (work.length >= SHORT_REPS.minReps) {
      runs.push({ work, restSec: rest });
      index = cursor;
    } else {
      index += 1;
    }
  }
  return runs;
}

/** Least accumulated time in a category's intensity before it names the session, hardest first. */
export const CLASSIFY_MINIMUM_SEC: readonly [WorkoutCategory, number][] = [
  ["sprint", 30],
  ["anaerobic", 120],
  ["vo2max", 360],
  ["threshold", 600],
  ["torque", 600],
  ["sweetSpot", 900],
  ["tempo", 900],
];
export const RECOVERY_IF = 0.6;
export const CLASSIFY_SHARE = 1.0 / 3;
const VO2_MINIMUM = 360;

/** One step's intensity as a category, on the library's bands. */
export function categoryOf(step: WorkoutStep): WorkoutCategory {
  const t = target(step);
  if (step.allOut) return step.durationSec <= 30 ? "sprint" : "anaerobic";
  if (step.cadence !== undefined && step.cadence <= 70 && t >= 0.8 && t < 1.06) return "torque";
  if (t >= 1.5) return "sprint";
  if (t >= 1.21 && t < 1.5) return "anaerobic";
  if (t >= 1.06 && t < 1.21) return "vo2max";
  if (t >= 0.95 && t < 1.06) return "threshold";
  if (t >= 0.84 && t < 0.95) return "sweetSpot";
  if (t >= 0.76 && t < 0.84) return "tempo";
  if (t >= 0.56 && t < 0.76) return "endurance";
  return "recovery";
}

/** Names a session by its hardest intensity ridden for long enough; warm-ups, cool-downs and free riding don't count. */
export function classify(steps: readonly WorkoutStep[]): WorkoutCategory {
  const seconds = new Map<WorkoutCategory, number>();
  const add = (c: WorkoutCategory, n: number) => seconds.set(c, (seconds.get(c) ?? 0) + n);
  for (const step of steps) {
    if (isWarmupOrCooldown(step) || step.freeRide) continue;
    if (step.kind !== "ramp" || step.durationSec <= 1) {
      add(categoryOf(step), step.durationSec);
      continue;
    }
    for (let second = 0; second < step.durationSec; second++) {
      const fraction = step.powerLow + ((step.powerHigh - step.powerLow) * second) / (step.durationSec - 1);
      add(categoryOf(makeStep("steady", 1, fraction)), 1);
    }
  }
  const shortReps = findShortReps(steps);
  let repSeconds = 0;
  for (const run of shortReps) repSeconds += workSec(run);
  if (repSeconds >= VO2_MINIMUM) {
    for (const run of shortReps) for (const step of run.work) add(categoryOf(step), -step.durationSec);
    add("vo2max", repSeconds);
  }
  let hard = 0;
  for (const [c, s] of seconds) if (c !== "endurance" && c !== "recovery") hard += s;
  for (const [category, minimum] of CLASSIFY_MINIMUM_SEC) {
    const time = seconds.get(category) ?? 0;
    if (time >= minimum && time >= hard * CLASSIFY_SHARE) return category;
  }
  const probe = makeTemplate({ id: `${CUSTOM_PREFIX}probe`, name: "", category: "endurance", summary: "", steps: [...steps] });
  return intensityFactor(probe, "indoor") < RECOVERY_IF ? "recovery" : "endurance";
}

/** The pattern of the set with the most work, when the workout is named VO2max for its short reps. */
export function shortRepsPatternOf(steps: readonly WorkoutStep[]): string | undefined {
  const runs = findShortReps(steps);
  let total = 0;
  for (const run of runs) total += workSec(run);
  if (total < VO2_MINIMUM || classify(steps) !== "vo2max") return undefined;
  let best: ShortReps | undefined;
  for (const run of runs) if (!best || workSec(best) < workSec(run)) best = run;
  return best ? shortRepsPattern(best) : undefined;
}

/** The kind as the builder and import show it: the category, with a short-rep set's work-to-rest pattern. */
export function kindTitle(template: WorkoutTemplate): string {
  const pattern = shortRepsPatternOf(template.steps);
  return pattern !== undefined ? `${CATEGORY_TITLES[template.category]} · ${pattern}` : CATEGORY_TITLES[template.category];
}

/** A workout the rider built, in the catalog's notation. */
export interface CustomWorkout {
  id: string;
  name: string;
  notation: string;
  notes: string;
  updatedAt: string;
}

/** The workout as the library, the player and the planner see it; nil when the notation doesn't parse or is empty. */
export function customTemplate(workout: CustomWorkout): WorkoutTemplate | undefined {
  let steps: WorkoutStep[];
  try {
    steps = parseNotation(workout.notation);
  } catch {
    return undefined;
  }
  if (steps.length === 0) return undefined;
  const category = classify(steps);
  return makeTemplate({
    id: workout.id,
    name: workout.name === "" ? "Custom workout" : workout.name,
    category,
    summary: workout.notes === "" ? `Your own ${CATEGORY_TITLES[category].toLowerCase()} workout.` : workout.notes,
    steps,
  });
}
