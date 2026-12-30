// Fitness, fatigue and form (spec/engine/training-load.md), ported from FitnessModel.swift and FitnessForecast.swift.
import type { EngineContext } from "../core/context";
import type { Activity, AthleteProfile, Instant, TrainingPlan } from "../core/models";

/** One day of the performance management chart. */
export interface FitnessPoint {
  date: Instant;
  tss: number;
  /** 42-day exponentially weighted load (CTL). */
  fitness: number;
  /** 7-day exponentially weighted load (ATL), or the rider's own constant. */
  fatigue: number;
  /** Yesterday's fitness minus yesterday's fatigue (TSB), so today's ride doesn't change today's form. */
  form: number;
}

export const FITNESS_DAYS = 42;
export const FATIGUE_DAYS = 7;

/** The rider's fatigue time constant, held to 4–12 days. */
export function fatigueTimeConstant(profile: Pick<AthleteProfile, "fatigueDays">): number {
  return Math.min(Math.max(profile.fatigueDays ?? FATIGUE_DAYS, 4), 12);
}

export type FormState = "fresh" | "neutral" | "productive" | "overreaching";

export function formState(form: number): FormState {
  if (form >= 5) return "fresh";
  if (form >= -10 && form < 5) return "neutral";
  if (form >= -30 && form < -10) return "productive";
  return "overreaching";
}

export const FORM_STATE_TITLES: Record<FormState, string> = {
  fresh: "Fresh",
  neutral: "Neutral",
  productive: "Productive",
  overreaching: "Very tired",
};

export const FORM_STATE_ADVICE: Record<FormState, string> = {
  fresh: "You're rested. A good day for a hard session.",
  neutral: "Balanced load. Train as planned.",
  productive: "Fatigue is building, as it should in a build week.",
  overreaching: "Deep fatigue. Consider an easy day.",
};

export interface SeriesOptions {
  initialFitness?: number;
  initialFatigue?: number;
  fatigueDays?: number;
}

/** Daily fitness, fatigue and form from `start` through `end`, seeded with the starting values. */
export function fitnessSeries(
  ctx: EngineContext,
  activities: readonly Activity[],
  start: Instant,
  end: Instant,
  options: SeriesOptions = {},
): FitnessPoint[] {
  const fatigueDays = options.fatigueDays ?? FATIGUE_DAYS;
  const daily = new Map<Instant, number>();
  for (const a of activities) {
    const day = ctx.cal.startOfDay(a.startDate);
    daily.set(day, (daily.get(day) ?? 0) + (a.tss ?? 0));
  }
  let fitness = options.initialFitness ?? 0;
  let fatigue = options.initialFatigue ?? 0;
  const points: FitnessPoint[] = [];
  const last = ctx.cal.startOfDay(end);
  for (let day = ctx.cal.startOfDay(start); day <= last; day = ctx.cal.addDays(day, 1)) {
    const tss = daily.get(day) ?? 0;
    const form = fitness - fatigue;
    fitness += (tss - fitness) / FITNESS_DAYS;
    fatigue += (tss - fatigue) / fatigueDays;
    points.push({ date: day, tss, fitness, fatigue, form });
  }
  return points;
}

/** Fitness gained per week over the last `days`: above ~8 risks overreaching. */
export function rampRate(points: readonly FitnessPoint[], days = 7): number {
  if (points.length <= days) return 0;
  return ((points[points.length - 1]!.fitness - points[points.length - 1 - days]!.fitness) * 7) / days;
}

/** Planned TSS per day from `start`: sessions still to do; skipped and missed count nothing. */
export function plannedLoad(ctx: EngineContext, plan: TrainingPlan, start: Instant): Map<Instant, number> {
  const load = new Map<Instant, number>();
  for (const week of plan.weeks) {
    for (const s of week.sessions) {
      if (s.status !== "planned" || s.activityID !== undefined) continue;
      const day = ctx.cal.startOfDay(s.date);
      if (day >= start) load.set(day, (load.get(day) ?? 0) + s.plannedTSS);
    }
  }
  return load;
}

function lastPlannedDay(ctx: EngineContext, plan: TrainingPlan): Instant | undefined {
  if (plan.weeks.length === 0) return undefined;
  let latest = plan.weeks[0]!.start;
  for (const w of plan.weeks) if (w.start > latest) latest = w.start;
  return ctx.cal.addDays(ctx.cal.startOfDay(latest), 6);
}

/**
 * Fitness, fatigue and form carried from today through the plan's last day, as if the plan is ridden as written.
 * Today folds in its still-planned sessions on top of what's already ridden.
 */
export function fitnessForecast(
  ctx: EngineContext,
  today: FitnessPoint,
  plan: TrainingPlan,
  end?: Instant,
  fatigueDays: number = FATIGUE_DAYS,
): FitnessPoint[] {
  const first = ctx.cal.startOfDay(today.date);
  const last = end !== undefined ? ctx.cal.startOfDay(end) : lastPlannedDay(ctx, plan);
  if (last === undefined || !(last > first)) return [];
  const load = plannedLoad(ctx, plan, first);
  const points: FitnessPoint[] = [];
  let fitness = today.fitness;
  let fatigue = today.fatigue;
  const remaining = load.get(first);
  if (remaining !== undefined && remaining > 0) {
    // Undo today's step to re-run it with the planned load added.
    const fitnessBefore = (today.fitness * FITNESS_DAYS - today.tss) / (FITNESS_DAYS - 1);
    const fatigueBefore = (today.fatigue * fatigueDays - today.tss) / (fatigueDays - 1);
    const tss = today.tss + remaining;
    fitness = fitnessBefore + (tss - fitnessBefore) / FITNESS_DAYS;
    fatigue = fatigueBefore + (tss - fatigueBefore) / fatigueDays;
    points.push({ date: first, tss, fitness, fatigue, form: today.form });
  } else {
    points.push(today);
  }
  for (let day = ctx.cal.addDays(first, 1); day <= last; day = ctx.cal.addDays(day, 1)) {
    const tss = load.get(day) ?? 0;
    const form = fitness - fatigue;
    fitness += (tss - fitness) / FITNESS_DAYS;
    fatigue += (tss - fatigue) / fatigueDays;
    points.push({ date: day, tss, fitness, fatigue, form });
  }
  return points;
}
