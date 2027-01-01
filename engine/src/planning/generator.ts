// Keeps the rolling plan a few weeks ahead (PlanGenerator in Replanner.swift): future weeks are rewritten freely, the
// current one only by the replanner.
import type { Instant } from "../core/calendar";
import type { EngineContext } from "../core/context";
import type { AthleteProfile, FitnessTest, TrainingFocus, TrainingPlan } from "../core/models";
import { DEFAULT_AVAILABILITY } from "../core/models";
import { round } from "../core/swift";
import { type CyclePosition, cyclePosition, startingTSSPerHour, targetTSS, trainingStatus } from "./periodization";
import { clone, defaultProfile, emptyPlan, isStrengthKind, templateIdOf, updatePlan, weekContaining, weekId } from "./plan";
import { includesTests } from "./profile";
import { FITNESS_DAYS } from "../metrics/fitness";
import { planWeek } from "./weekPlanner";

/** Weeks planned after the current one. */
export const WEEKS_AHEAD = 3;

export function extendPlan(
  ctx: EngineContext,
  existing: TrainingPlan | undefined,
  profile: AthleteProfile,
  fitness: number,
  today: Instant,
  regenerateFuture = false,
): TrainingPlan {
  const cal = ctx.cal;
  const currentStart = cal.startOfWeek(today);
  let plan: TrainingPlan = existing ? clone(existing) : emptyPlan(ctx, currentStart);
  if (!ctx.lib.isLoaded) return plan;
  let projected = fitness;
  for (let offset = 0; offset <= WEEKS_AHEAD; offset++) {
    const start = cal.addDays(currentStart, 7 * offset);
    const position = cyclePosition(ctx, start, plan.anchor);
    const target = targetTSS(position, projected, profile);
    const id = cal.day(start);
    const exists = plan.weeks.some((w) => weekId(ctx, w) === id);
    if (!exists || (regenerateFuture && offset > 0)) {
      const recent = recentTemplates(ctx, start, plan);
      const test = testWeek(ctx, position, projected, profile, plan, start);
      plan = updatePlan(
        ctx,
        plan,
        planWeek(ctx, start, position, target, profile, {
          avoiding: recent,
          test,
          status: trainingStatus(projected, profile.focus),
        }),
      );
    }
    projected += (target / 7 - projected) * (1 - Math.pow(1 - 1 / FITNESS_DAYS, 7));
  }
  return { ...plan, updatedAt: ctx.now };
}

/** One cycle for a template rider of this focus and hours, for browsing before signing in. */
export function samplePlan(ctx: EngineContext, focus: TrainingFocus, weeklyHours: number, start: Instant): TrainingPlan {
  let defaultMinutes = 0;
  for (const v of Object.values(DEFAULT_AVAILABILITY)) defaultMinutes += v ?? 0;
  const scale = (weeklyHours * 60) / defaultMinutes;
  const availability = Object.fromEntries(
    Object.entries(DEFAULT_AVAILABILITY).map(([day, minutes]) => [day, round(((minutes ?? 0) * scale) / 15) * 15]),
  );
  const profile = defaultProfile(ctx, { focus, weeklyHours, availability });
  const monday = ctx.cal.startOfWeek(start);
  const fitness = (weeklyHours * startingTSSPerHour(focus)) / 7;
  return extendPlan(ctx, emptyPlan(ctx, monday), profile, fitness, monday);
}

/** The workouts of the two weeks before `start`, so a week never repeats the ones just ridden. Sorted. */
export function recentTemplates(ctx: EngineContext, start: Instant, plan: TrainingPlan): string[] {
  const ids = new Set<string>();
  for (const w of plan.weeks) {
    if (w.start < start && ctx.cal.daysBetween(w.start, start) <= 14) for (const s of w.sessions) ids.add(templateIdOf(s.kind));
  }
  return [...ids].sort();
}

/**
 * After onboarding or a settings change: replan the rest of this week, keeping what's done, and the weeks after.
 * `strengthFromToday` (strength turned on or its count changed) keeps the week's strength to the days left.
 */
export function regenerateCurrentWeek(
  ctx: EngineContext,
  existing: TrainingPlan,
  profile: AthleteProfile,
  fitness: number,
  today: Instant,
  strengthFromToday = false,
): TrainingPlan {
  if (!ctx.lib.isLoaded) return existing;
  const cal = ctx.cal;
  let plan = clone(existing);
  const start = cal.startOfWeek(today);
  const position = cyclePosition(ctx, start, plan.anchor);
  const target = targetTSS(position, fitness, profile);
  const test = testWeek(ctx, position, fitness, profile, plan, start);
  const todayStart = cal.startOfDay(today);
  const kept = (weekContaining(ctx, plan, today)?.sessions ?? []).filter((s) => s.date < todayStart || s.status === "completed");
  // Opting in mid-week puts strength on the days left, not on days already gone.
  const strengthRest = strengthFromToday
    ? {
        allows: (d: number) => {
          const day = cal.addDays(start, d);
          return day >= todayStart && !kept.some((k) => cal.isSameDay(k.date, day));
        },
        already: kept.filter((s) => isStrengthKind(s.kind)).length,
      }
    : undefined;
  const fresh = planWeek(ctx, start, position, target, profile, {
    avoiding: recentTemplates(ctx, start, plan),
    test,
    status: trainingStatus(fitness, profile.focus),
    strengthRest,
  });
  const week = {
    ...fresh,
    sessions: [
      ...kept,
      ...fresh.sessions.filter((s) => s.date >= todayStart && !kept.some((k) => cal.isSameDay(k.date, s.date))),
    ],
  };
  plan = updatePlan(ctx, plan, week);
  return extendPlan(ctx, plan, profile, fitness, today, true);
}

/** The test a week carries: FTP every other cycle (and the first week with no history), durability every fourth build. */
export function testWeek(
  ctx: EngineContext,
  position: CyclePosition,
  fitness: number,
  profile: AthleteProfile,
  plan: TrainingPlan,
  start: Instant,
): FitnessTest | undefined {
  if (!includesTests(profile)) return undefined;
  const ftpTest: FitnessTest = profile.hasSmartTrainer ? "ramp" : "ftp20";
  const firstWeek = ctx.cal.daysBetween(plan.anchor, start) < 7;
  if (firstWeek && fitness < 5 && profile.ftpOverride === undefined) return ftpTest;
  if (position.weekInCycle === 1 && position.cycle > 1 && position.cycle % 2 === 1) return ftpTest;
  if (position.cycle % 4 === 0 && position.weekInCycle === 3) return "aerobicDurability";
  return undefined;
}
