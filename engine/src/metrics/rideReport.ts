// The ride summary's report (spec/engine/training-summary.md, Ride report): this week against the plan with the ride
// in it, the on-plan streak, how the ride moved fitness, fatigue and form, and its power bests against the window's.
import type { EngineContext } from "../core/context";
import type { Activity, Instant, TrainingPlan } from "../core/models";
import { addSeconds } from "../core/calendar";
import { weekPlannedMinutes, weekPlannedTSS } from "../planning/plan";
import { fitnessSeries, type FormState, formState } from "./fitness";
import { curveSince } from "./powerCurve";
import { planStreak } from "./summary";

/** The durations the summary compares, as Progress's power bests and Zwift's report do (convention: Coggan profile). */
export const REPORT_BEST_DURATIONS = [5, 60, 300, 1200];
/** Bests are against the last 90 days, the window of Progress's power curve (convention: Zephyr). */
export const REPORT_BEST_DAYS = 90;
/** Weeks looked back for the streak, as Progress counts it. */
const STREAK_WEEKS = 26;
/** A week is on plan at this share of its planned load, the streak's line in Progress (convention: Zephyr). */
export const ON_PLAN_SHARE = 0.75;

export interface ReportWeek {
  start: Instant;
  plannedMinutes: number;
  doneMinutes: number;
  plannedTSS: number;
  doneTSS: number;
  /** This ride's part of `doneMinutes` and `doneTSS`. */
  rideMinutes: number;
  rideTSS: number;
}

export interface ReportForm {
  fitness: number;
  fatigue: number;
  form: number;
  state: FormState;
}

export interface ReportBest {
  seconds: number;
  /** This ride's best average power over `seconds`, from the engine's mean-max. */
  ride?: number;
  /** The best of every other ride in the window. */
  best?: number;
}

export interface RideReport {
  week?: ReportWeek;
  streak: { weeks: number; thisWeekCounts: boolean; share: number };
  /** `before`: the ride's day without it, form as the rider started; `after`: with it, form as tomorrow starts. */
  form: { before: ReportForm; after: ReportForm };
  bests: { windowDays: number; durations: ReportBest[] };
}

const minutes = (a: Activity) => (a.movingSec ?? a.durationSec) / 60;

/** The report as if `ride` were saved; `activities` may hold it already (a saved ride asked again) and it counts once. */
export function rideReport(
  ctx: EngineContext,
  plan: TrainingPlan,
  activities: readonly Activity[],
  ride: Activity,
  fatigueDays: number,
): RideReport {
  const cal = ctx.cal;
  const others = activities.filter((a) => a.id !== ride.id);
  const all = [...others, ride];
  const thisWeek = cal.startOfWeek(ride.startDate);

  const weekLoad = (start: Instant) => {
    const end = cal.addDays(start, 7);
    const inWeek = all.filter((a) => a.startDate >= start && a.startDate < end);
    const planned = plan.weeks.find((w) => cal.isSameDay(w.start, start));
    return {
      start,
      plannedMinutes: planned ? weekPlannedMinutes(planned) : 0,
      doneMinutes: inWeek.reduce((t, a) => t + minutes(a), 0),
      plannedTSS: planned ? weekPlannedTSS(planned) : 0,
      doneTSS: inWeek.reduce((t, a) => t + (a.tss ?? 0), 0),
      hasPlan: planned !== undefined,
    };
  };

  const current = weekLoad(thisWeek);
  const finished = Array.from({ length: STREAK_WEEKS }, (_, i) => weekLoad(cal.addDays(thisWeek, -7 * (STREAK_WEEKS - i))));
  const thisWeekCounts = current.plannedTSS > 0 && current.doneTSS >= current.plannedTSS * ON_PLAN_SHARE;
  const streak = planStreak(finished.map((w) => ({ planned: w.plannedTSS, done: w.doneTSS }))) + (thisWeekCounts ? 1 : 0);

  const day = cal.startOfDay(ride.startDate);
  const first = all.reduce((m, a) => (a.startDate < m ? a.startDate : m), ride.startDate);
  const without = fitnessSeries(ctx, others, first, day, { fatigueDays }).at(-1)!;
  const withRide = fitnessSeries(ctx, all, first, day, { fatigueDays }).at(-1)!;
  const tomorrow = withRide.fitness - withRide.fatigue;

  const curve = curveSince(others, addSeconds(ride.startDate, -REPORT_BEST_DAYS * 86_400));
  const durations = REPORT_BEST_DURATIONS.map((seconds) => {
    const r = ride.meanMax?.[String(seconds)];
    const b = curve[String(seconds)];
    return { seconds, ...(r !== undefined ? { ride: r } : {}), ...(b !== undefined ? { best: b } : {}) };
  });

  const { hasPlan, ...week } = current;
  return {
    ...(hasPlan ? { week: { ...week, rideMinutes: minutes(ride), rideTSS: ride.tss ?? 0 } } : {}),
    streak: { weeks: streak, thisWeekCounts, share: current.plannedTSS > 0 ? current.doneTSS / current.plannedTSS : 0 },
    form: {
      before: { fitness: without.fitness, fatigue: without.fatigue, form: without.form, state: formState(without.form) },
      after: { fitness: withRide.fitness, fatigue: withRide.fatigue, form: tomorrow, state: formState(tomorrow) },
    },
    bests: { windowDays: REPORT_BEST_DAYS, durations },
  };
}
