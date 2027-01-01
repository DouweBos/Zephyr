// What to lift next time (spec/engine/strength-load.md, Progression): double progression from the last log of an exercise.
import type { Instant } from "../core/calendar";
import type {
  Activity,
  Equipment,
  Exercise,
  MovementPattern,
  StrengthLog,
  StrengthPrescription,
} from "../core/models";
import type { Library } from "./library";
import { strengthLogLoad } from "./strength";

/** Reps above the prescription before the weight goes up (convention: double progression; unreviewed). */
export const REP_RANGE = 2;
/** Bodyweight moves climb further before they call for a harder variant. */
export const BODYWEIGHT_REP_RANGE = 4;
/** Holds and carries: 5 s more each time, up to 15 s over the prescription. */
export const TIMED_STEP_SEC = 5;
export const TIMED_RANGE_SEC = 15;
/** A step of the last weight: large-muscle (lower-body) lifts 5%, small-muscle (upper-body and trunk) ones 2.5% [ACSM]. */
export const STEP_FRACTION = { lowerBody: 0.05, upperBody: 0.025 };
/** A jump the equipment forces above this waits for more reps first. */
export const MAX_STEP_FRACTION = 0.1;
/** Reps (or seconds) above the prescription before such a jump: about 2–2.5% 1RM a rep pays for 10%. */
export const WIDE_REP_RANGE = 4;
export const WIDE_TIMED_RANGE_SEC = 30;
const LOWER_BODY: ReadonlySet<MovementPattern> = new Set([
  "squat", "hinge", "lunge", "stepUp", "hip", "calf", "plyometric", "carry",
]);

/** What weights there are: gym plates in 2.5 kg steps, dumbbells 2 kg to 20 kg then 2.5 kg, kettlebells 4 kg. */
export type Implement = "plates" | "dumbbells" | "kettlebell";

/** How a loaded variant steps its weight. */
export interface Loading {
  implement: Implement;
  lowerBody: boolean;
}

/** The loading of an exercise's variant for the equipment, or nothing for a bodyweight one. */
export function loadingOf(exercise: Exercise | undefined, equipment: Equipment): Loading | undefined {
  const variant = exercise?.variants[equipment] ?? exercise?.variants.none;
  if (!exercise || !variant?.isLoaded || equipment === "none") return undefined;
  const implement: Implement = variant.implement ?? (equipment === "gym" ? "plates" : "dumbbells");
  return { implement, lowerBody: LOWER_BODY.has(exercise.pattern) };
}

/** The next weight the implement comes in above `kg`. */
export function sizeAbove(kg: number, implement: Implement): number {
  const eps = 1e-9;
  if (implement === "kettlebell") return (Math.floor(kg / 4 + eps) + 1) * 4;
  if (implement === "dumbbells" && kg < 20 - eps) return (Math.floor(kg / 2 + eps) + 1) * 2;
  return (Math.floor(kg / 2.5 + eps) + 1) * 2.5;
}

/** The size nearest to the last weight plus its step, and at least the next size up. */
export function steppedWeight(lastKg: number, loading: Loading): number {
  const target = lastKg * (1 + (loading.lowerBody ? STEP_FRACTION.lowerBody : STEP_FRACTION.upperBody));
  let weight = sizeAbove(lastKg, loading.implement);
  for (;;) {
    const next = sizeAbove(weight, loading.implement);
    if (Math.abs(next - target) >= Math.abs(weight - target)) return weight;
    weight = next;
  }
}
/** A set rated this hard holds the load where it is. */
export const HOLD_RPE = 9.5;

export interface LoggedSet {
  reps: number;
  weightKg: number;
}

/** An exercise's sets the last time it was done. */
export interface LastSets {
  performedAt: Instant;
  templateID: string;
  isTimed: boolean;
  sets: LoggedSet[];
}

export type TargetReason = "start" | "addWeight" | "addRep" | "repeat" | "harderVariant";

export interface StrengthTarget {
  /** Reps, or seconds for a timed exercise. */
  reps: number;
  /** For a loaded variant with a last time to go from. */
  weightKg?: number;
  reason: TargetReason;
}

const byRecent = (a: StrengthLog, b: StrengthLog) => (a.performedAt < b.performedAt ? 1 : a.performedAt > b.performedAt ? -1 : 0);

/** The latest log with completed sets of the exercise, done with the same equipment (or none recorded). */
export function lastSets(logs: StrengthLog[], exerciseID: string, equipment: Equipment): LastSets | undefined {
  for (const log of [...logs].sort(byRecent)) {
    if (log.equipment !== undefined && log.equipment !== equipment) continue;
    const entry = log.exercises.find((e) => e.exerciseID === exerciseID && !(e.skipped ?? false));
    const done = entry?.sets.filter((s) => s.completed) ?? [];
    if (!entry || done.length === 0) continue;
    return {
      performedAt: log.performedAt,
      templateID: log.templateID,
      isTimed: entry.isTimed ?? false,
      sets: done.map((s) => ({ reps: s.reps, weightKg: s.weightKg })),
    };
  }
  return undefined;
}

/**
 * Double progression: every prescribed set done at the top of the range steps the weight up (a share of the last
 * weight, rounded to what the equipment comes in) and drops back to the prescribed reps; otherwise one more rep (5 s
 * for a hold) at the same weight. A jump over 10% widens the range first. Sets missed, or one rated 9.5 or more,
 * repeat last time. Bodyweight moves add reps until they call for a harder variant.
 */
export function nextTarget(
  prescription: StrengthPrescription,
  last: LastSets | undefined,
  loading: Loading | undefined,
  ratings: (number | undefined)[] = [],
): StrengthTarget {
  if (!last || last.sets.length === 0) return { reps: prescription.reps, reason: "start" };
  const timed = prescription.isTimed;
  const step = timed ? TIMED_STEP_SEC : 1;
  const weight = loading ? Math.max(...last.sets.map((s) => s.weightKg)) : undefined;
  const stepped = loading && weight !== undefined ? steppedWeight(weight, loading) : undefined;
  const wide = stepped !== undefined && weight !== undefined && stepped - weight > weight * MAX_STEP_FRACTION + 1e-9;
  const range = timed
    ? wide ? WIDE_TIMED_RANGE_SEC : TIMED_RANGE_SEC
    : !loading ? BODYWEIGHT_REP_RANGE : wide ? WIDE_REP_RANGE : REP_RANGE;
  const top = prescription.reps + range;
  const fewest = Math.min(...last.sets.map((s) => s.reps));
  const missed = last.sets.length < prescription.sets;
  if (missed || ratings.some((r) => r !== undefined && r >= HOLD_RPE)) {
    return { reps: Math.max(Math.min(fewest, top), prescription.reps), weightKg: weight, reason: "repeat" };
  }
  if (fewest >= top) {
    if (stepped !== undefined) return { reps: prescription.reps, weightKg: stepped, reason: "addWeight" };
    return { reps: top, weightKg: weight, reason: "harderVariant" };
  }
  return { reps: Math.min(Math.max(fewest + step, prescription.reps), top), weightKg: weight, reason: "addRep" };
}

/** A logged strength session as Progress lists it. */
export interface StrengthSessionBrief {
  activityId: string;
  templateID: string;
  name: string;
  performedAt: Instant;
  durationMinutes: number;
  completedSets: number;
  volumeKg: number;
  tss: number;
}

export interface StrengthProgress {
  equipment: Equipment;
  /** Each exercise's last sets, by exercise id. */
  last: Record<string, LastSets>;
  /** The next target for every exercise of every session, by template id then exercise id. */
  next: Record<string, Record<string, StrengthTarget>>;
  /** The latest logged sessions, newest first. */
  recent: StrengthSessionBrief[];
  /** Sessions logged in the last 28 days. */
  last28Days: number;
}

/** The rider's strength history and what to lift next in every session, for the player, the library and Progress. */
export function strengthProgress(
  lib: Library,
  activities: Activity[],
  equipment: Equipment,
  now: Instant,
  recentCount = 10,
): StrengthProgress {
  const logged = activities.filter((a) => a.strength !== undefined);
  const logs = logged.map((a) => a.strength!);
  const last: Record<string, LastSets> = {};
  for (const exercise of lib.catalog.exercises) {
    const sets = lastSets(logs, exercise.id, equipment);
    if (sets) last[exercise.id] = sets;
  }
  const next: Record<string, Record<string, StrengthTarget>> = {};
  for (const session of lib.strengthSessions) {
    const targets: Record<string, StrengthTarget> = {};
    for (const p of session.exercises) {
      const ratings = ratingsOf(logs, p.exerciseID, last[p.exerciseID]);
      targets[p.exerciseID] = nextTarget(p, last[p.exerciseID], loadingOf(lib.exercise(p.exerciseID), equipment), ratings);
    }
    next[session.id] = targets;
  }
  const cutoff = Date.parse(now) - 28 * 86_400_000;
  const recent = [...logged]
    .sort((a, b) => (a.startDate < b.startDate ? 1 : a.startDate > b.startDate ? -1 : 0))
    .slice(0, recentCount)
    .map((a): StrengthSessionBrief => {
      const log = a.strength!;
      const done = log.exercises.filter((e) => !(e.skipped ?? false)).flatMap((e) => e.sets.filter((s) => s.completed));
      return {
        activityId: a.id,
        templateID: log.templateID,
        name: a.name,
        performedAt: log.performedAt,
        durationMinutes: log.durationMinutes,
        completedSets: done.length,
        volumeKg: strengthVolumeKg(log),
        tss: a.tss ?? strengthLogLoad(log, lib.strengthSession(log.templateID)),
      };
    });
  return {
    equipment,
    last,
    next,
    recent,
    last28Days: logged.filter((a) => Date.parse(a.startDate) >= cutoff).length,
  };
}

/** Reps × weight over completed sets of exercises not skipped; holds and carries (seconds, not reps) add none. */
export function strengthVolumeKg(log: StrengthLog): number {
  let volume = 0;
  for (const e of log.exercises) {
    if (e.skipped || e.isTimed) continue;
    for (const s of e.sets) if (s.completed) volume += s.reps * s.weightKg;
  }
  return volume;
}

function ratingsOf(logs: StrengthLog[], exerciseID: string, last: LastSets | undefined): (number | undefined)[] {
  if (!last) return [];
  const log = logs.find((l) => l.performedAt === last.performedAt && l.templateID === last.templateID);
  return log?.exercises.find((e) => e.exerciseID === exerciseID)?.sets.filter((s) => s.completed).map((s) => s.rpe) ?? [];
}
