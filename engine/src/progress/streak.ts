// Days the plan was kept: every session done, or a rest day rested (PlanStreak.swift). Rest grows it; riding every
// day hard doesn't.
import type { Instant } from "../core/calendar";
import type { EngineContext } from "../core/context";
import type { Activity, TrainingPlan } from "../core/models";
import { needsRecovery } from "../planning/replanner";

/** One day of the plan and whether it was kept; absent `kept` for today while it's still open. */
export interface StreakDay {
  date: Instant;
  kept?: boolean;
}

const ms = Date.parse;

/** Every day the plan covers, from its first week through today. */
export function streakDays(ctx: EngineContext, plan: TrainingPlan, activities: readonly Activity[], now: Instant): StreakDay[] {
  const cal = ctx.cal;
  const today = ms(cal.startOfDay(now));
  const hardDays = new Set(activities.filter(needsRecovery).map((a) => cal.day(a.startDate)));
  const days: StreakDay[] = [];
  for (const week of [...plan.weeks].sort((a, b) => ms(a.start) - ms(b.start))) {
    for (let offset = 0; offset < 7; offset++) {
      const date = cal.addDays(week.start, offset);
      if (ms(date) > today) continue;
      const sessions = week.sessions.filter((s) => cal.isSameDay(s.date, date) && s.status !== "skipped");
      let kept: boolean | undefined;
      if (sessions.length === 0) {
        // A rest day is only settled once it's over.
        kept = ms(date) < today ? !hardDays.has(cal.day(date)) : undefined;
      } else if (sessions.every((s) => s.status === "completed")) {
        kept = true;
      } else {
        kept = ms(date) < today ? false : undefined;
      }
      days.push(kept === undefined ? { date } : { date, kept });
    }
  }
  return days;
}

/** Kept days in a row up to today (today counts once kept); a day the plan doesn't cover ends a run. */
export function currentStreak(ctx: EngineContext, days: readonly StreakDay[]): number {
  let run = 0;
  let expected: Instant | undefined;
  for (let i = days.length - 1; i >= 0; i--) {
    const day = days[i]!;
    if (expected !== undefined && !ctx.cal.isSameDay(day.date, expected)) break;
    expected = ctx.cal.addDays(day.date, -1);
    if (day.kept === undefined) continue;
    if (!day.kept) break;
    run += 1;
  }
  return run;
}

/** The day each run first reached `length` kept days, oldest first. */
export function streakMilestones(ctx: EngineContext, days: readonly StreakDay[], length: number): Instant[] {
  const dates: Instant[] = [];
  let run = 0;
  let previous: Instant | undefined;
  for (const day of days) {
    if (previous !== undefined && ctx.cal.daysBetween(previous, day.date) !== 1) run = 0;
    previous = day.date;
    if (day.kept === true) {
      run += 1;
      if (run === length) dates.push(day.date);
    } else if (day.kept === false) run = 0;
  }
  return dates;
}

export function bestStreak(ctx: EngineContext, days: readonly StreakDay[]): number {
  let best = 0;
  let run = 0;
  let previous: Instant | undefined;
  for (const day of days) {
    if (previous !== undefined && ctx.cal.daysBetween(previous, day.date) !== 1) run = 0;
    previous = day.date;
    if (day.kept === true) run += 1;
    else if (day.kept === false) run = 0;
    best = Math.max(best, run);
  }
  return best;
}
