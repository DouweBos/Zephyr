// The days a change to the plan rewrote, for showing the rider what moved (PlanDayChange in NudgePlanner.swift).
import type { Instant } from "../core/calendar";
import type { EngineContext } from "../core/context";
import type { TrainingPlan } from "../core/models";
import { sessionsOn, weekContaining } from "./plan";
import { sessionName } from "./replanner";

export interface PlanDayChange {
  date: Instant;
  before: string[];
  after: string[];
  /** The day's first planned session after the change; undefined when the day is now a rest day. */
  sessionID?: string;
}

function names(ctx: EngineContext, plan: TrainingPlan, day: Instant): string[] {
  const week = weekContaining(ctx, plan, day);
  return (week ? sessionsOn(ctx, week, day) : []).filter((s) => s.status === "planned").map((s) => sessionName(ctx, s));
}

/** Days from `start` on, up to `days` of them, whose planned sessions differ between the two plans. */
export function planDayChanges(
  ctx: EngineContext,
  old: TrainingPlan,
  next: TrainingPlan,
  start: Instant,
  days = 14,
): PlanDayChange[] {
  const first = ctx.cal.startOfDay(start);
  const out: PlanDayChange[] = [];
  for (let offset = 0; offset < days; offset++) {
    const day = ctx.cal.addDays(first, offset);
    const before = names(ctx, old, day);
    const after = names(ctx, next, day);
    if (before.length === after.length && before.every((n, i) => n === after[i])) continue;
    const week = weekContaining(ctx, next, day);
    const opens = week ? sessionsOn(ctx, week, day).find((s) => s.status === "planned")?.id : undefined;
    const change: PlanDayChange = { date: day, before, after };
    if (opens !== undefined) change.sessionID = opens;
    out.push(change);
  }
  return out;
}
