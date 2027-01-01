// Rolling pro-style periodization with no event (spec/engine/periodization.md), ported from Periodization.swift and
// TrainingStatus.swift: four-week cycles of base and build ending in a recovery week.
import type { Instant } from "../core/calendar";
import type { EngineContext } from "../core/context";
import type { AthleteProfile, ComebackBreak, TrainingFocus, TrainingPhase, WorkoutCategory } from "../core/models";
import { isOnRamp } from "../core/models";
import { round } from "../core/swift";
import { COMEBACK_STARTING_TSS_PER_HOUR } from "./breaks";
import { FITNESS_DAYS } from "../metrics/fitness";

/** Where a week sits in the never-ending sequence of four-week cycles. */
export interface CyclePosition {
  /** 1-based. */
  cycle: number;
  /** 1…4. */
  weekInCycle: number;
  phase: TrainingPhase;
}

export const CYCLE_LENGTH = 4;

export function phasesForCycle(cycle: number): TrainingPhase[] {
  return cycle % 2 === 1 ? ["base", "base", "build", "recovery"] : ["base", "build", "build", "recovery"];
}

export function cyclePosition(ctx: EngineContext, weekStart: Instant, anchor: Instant): CyclePosition {
  const weeks = Math.max(0, Math.trunc(ctx.cal.daysBetween(ctx.cal.startOfWeek(anchor), weekStart) / 7));
  const cycle = Math.trunc(weeks / CYCLE_LENGTH) + 1;
  const weekInCycle = (weeks % CYCLE_LENGTH) + 1;
  return { cycle, weekInCycle, phase: phasesForCycle(cycle)[weekInCycle - 1]! };
}

/** A week of endurance riding with no history: about 42 TSS an hour. */
export const STARTING_TSS_PER_HOUR = 42;

/** The on-ramps start lower: mostly easy riding while the habit and the base form. */
export function startingTSSPerHour(focus: TrainingFocus, comeback?: ComebackBreak): number {
  switch (focus) {
    case "gettingStarted":
      return 30;
    case "comeback":
      return COMEBACK_STARTING_TSS_PER_HOUR[comeback ?? "oneToThreeMonths"];
    default:
      return STARTING_TSS_PER_HOUR;
  }
}

/** The share of the gap between daily load and fitness that fitness closes in a week (42-day constant). */
export const WEEKLY_FITNESS_RESPONSE = 1 - Math.exp(-7 / FITNESS_DAYS);

/** Fitness points a week the load may climb: 4 for a low base, up to 8 once fitness is around 64. */
export function rampPoints(fitness: number): number {
  return Math.min(8, Math.max(4, fitness / 8));
}

/** The week's load target: follows fitness, nudged up every cycle, capped by the hours available and a safe ramp. */
export function targetTSS(position: CyclePosition, fitness: number, profile: AthleteProfile): number {
  let minutes = 0;
  for (let d = 1; d <= 7; d++) minutes += profile.availability[String(d)] ?? 0;
  const available = minutes / 60;
  const hours = Math.min(profile.weeklyHours, available);
  const ceiling = hours * 60;
  const baseline = fitness > 5 ? fitness * 7 : hours * startingTSSPerHour(profile.focus, profile.comebackBreak);
  const multiplier =
    position.phase === "base"
      ? position.weekInCycle === 1 ? 1.2 : 1.25
      : position.phase === "build"
        ? position.weekInCycle === 3 ? 1.3 : 1.25
        : 0.7;
  const rampCap = fitness > 5 ? (fitness + rampPoints(fitness) / WEEKLY_FITNESS_RESPONSE) * 7 : ceiling;
  const target = baseline * multiplier;
  return round(Math.min(target, ceiling, position.phase === "recovery" ? target : rampCap));
}

/** Cycles Get started plans one quality session a week before moving to two. */
export const ON_RAMP_CYCLES = 2;

/** Quality sessions per week, by phase. */
export function keySessionCount(phase: TrainingPhase, focus: TrainingFocus, cycle: number, availableDays: number): number {
  let wanted: number;
  if (phase === "recovery") wanted = 1;
  else if (focus === "gettingStarted" && cycle <= ON_RAMP_CYCLES) wanted = 1;
  else if (phase === "base" && focus === "comeback") wanted = 1;
  else wanted = 2;
  return Math.min(wanted, Math.max(0, availableDays - 1));
}

/** Whether the rider opted in to strength: opted out (0 a week), nothing plans or offers a strength session. */
export const plansStrength = (profile: Pick<AthleteProfile, "strengthPerWeek">): boolean => profile.strengthPerWeek > 0;

export function strengthCount(phase: TrainingPhase, profile: AthleteProfile): number {
  if (!plansStrength(profile)) return 0;
  return phase === "base" ? Math.min(profile.strengthPerWeek, 2) : 1;
}

/** Which kinds of quality session the focus calls for in each phase; the planner rotates through them. */
export function keyCategories(focus: TrainingFocus, phase: TrainingPhase): WorkoutCategory[] {
  if (phase === "recovery") {
    if (focus === "gettingStarted") return ["sweetSpot"];
    if (focus === "comeback") return ["threshold"];
    return ["threshold", "vo2max"];
  }
  const table: Record<TrainingFocus, Record<"base" | "build", WorkoutCategory[]>> = {
    gettingStarted: { base: ["tempo", "sweetSpot", "torque"], build: ["sweetSpot", "threshold", "sweetSpot", "vo2max"] },
    comeback: { base: ["tempo", "sweetSpot", "torque"], build: ["sweetSpot", "threshold", "vo2max", "threshold"] },
    allRound: { base: ["sweetSpot", "tempo", "torque", "sweetSpot", "sprint"], build: ["vo2max", "threshold", "anaerobic", "threshold"] },
    climbing: { base: ["sweetSpot", "torque", "tempo"], build: ["threshold", "vo2max", "sweetSpot", "threshold"] },
    sprint: { base: ["sprint", "torque", "tempo", "sweetSpot"], build: ["anaerobic", "sprint", "vo2max", "anaerobic"] },
    endurance: { base: ["tempo", "torque", "sweetSpot"], build: ["sweetSpot", "vo2max", "threshold", "tempo"] },
  };
  return [...table[focus][phase]];
}

export type TrainingStatus = "lessTrained" | "trained";

/** Fitness (chronic load, TSS a day) from which a rider counts as trained. */
export const TRAINED_FITNESS = 50;

/** The on-ramps are less trained whatever their load; otherwise fitness decides. */
export function trainingStatus(fitness: number, focus: TrainingFocus): TrainingStatus {
  return isOnRamp(focus) || fitness < TRAINED_FITNESS ? "lessTrained" : "trained";
}
