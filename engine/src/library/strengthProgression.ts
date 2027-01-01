// What to lift next time (spec/engine/strength-load.md, Progression): double progression from the last log of an exercise.
import type { Instant } from "../core/calendar";
import type { Activity, Equipment, StrengthLog, StrengthPrescription } from "../core/models";
import type { Library } from "./library";
import { strengthLogLoad } from "./strength";

/** Reps above the prescription before the weight goes up (convention: double progression; unreviewed). */
export const REP_RANGE = 2;
/** Bodyweight moves climb further before they call for a harder variant. */
export const BODYWEIGHT_REP_RANGE = 4;
/** Holds and carries: 5 s more each time, up to 15 s over the prescription. */
export const TIMED_STEP_SEC = 5;
export const TIMED_RANGE_SEC = 15;
/** The smallest jump a barbell (2.5 kg) or a pair of dumbbells (2 kg) usually allows. */
export const WEIGHT_STEP_KG: Record<Equipment, number> = { gym: 2.5, home: 2, none: 0 };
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
 * Double progression: every prescribed set done at the top of the range adds weight and drops back to the prescribed
 * reps; otherwise one more rep (5 s for a hold) at the same weight. Sets missed, or one rated 9.5 or more, repeat last
 * time. Bodyweight moves add reps until they call for a harder variant.
 */
export function nextTarget(
  prescription: StrengthPrescription,
  last: LastSets | undefined,
  loaded: boolean,
  equipment: Equipment,
  ratings: (number | undefined)[] = [],
): StrengthTarget {
  if (!last || last.sets.length === 0) return { reps: prescription.reps, reason: "start" };
  const timed = prescription.isTimed;
  const step = timed ? TIMED_STEP_SEC : 1;
  const top = prescription.reps + (timed ? TIMED_RANGE_SEC : loaded ? REP_RANGE : BODYWEIGHT_REP_RANGE);
  const weight = loaded ? Math.max(...last.sets.map((s) => s.weightKg)) : undefined;
  const fewest = Math.min(...last.sets.map((s) => s.reps));
  const missed = last.sets.length < prescription.sets;
  if (missed || ratings.some((r) => r !== undefined && r >= HOLD_RPE)) {
    return { reps: Math.max(Math.min(fewest, top), prescription.reps), weightKg: weight, reason: "repeat" };
  }
  if (fewest >= top) {
    if (loaded && weight !== undefined && WEIGHT_STEP_KG[equipment] > 0) {
      return { reps: prescription.reps, weightKg: weight + WEIGHT_STEP_KG[equipment], reason: "addWeight" };
    }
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
      const variant = lib.exercise(p.exerciseID)?.variants[equipment] ?? lib.exercise(p.exerciseID)?.variants.none;
      const ratings = ratingsOf(logs, p.exerciseID, last[p.exerciseID]);
      targets[p.exerciseID] = nextTarget(p, last[p.exerciseID], variant?.isLoaded ?? false, equipment, ratings);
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
