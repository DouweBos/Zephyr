// What the planner allows on each planned session, worked out here so the apps and web show only what it would take.
import type { DayString } from "../core/calendar";
import type { EngineContext } from "../core/context";
import type { AthleteProfile, PlannedSession, StrengthPhase, TrainingWeek } from "../core/models";
import { closestStrength, estimatedTSS } from "../library/strength";
import { moveSession, PlanEditError } from "./edits";
import { shuffleSession, type TrainingState } from "./orchestration";
import { plansStrength } from "./periodization";
import { isOutdoorRide, isRideKind, templateIdOf, weekDays } from "./plan";

export interface Allowed {
  allowed: boolean;
  reason?: string;
}

export interface SessionActions {
  /** Each day of its week from today on, other than its own: whether a move there would be taken, and why not. */
  moveTo: (Allowed & { day: DayString })[];
  rideIndoors: Allowed;
  anotherLikeThis: Allowed;
  /** The strength session of about its load, as a swap option id, for a ride; null otherwise or when opted out of strength. */
  strength: { option: string; templateID: string; tss: number } | null;
}

const yes: Allowed = { allowed: true };
const no = (reason: string): Allowed => ({ allowed: false, reason });

export function rideIndoorsAllowed(session: PlannedSession, hasSmartTrainer: boolean): Allowed {
  if (session.status !== "planned") return no("Only a planned ride can go indoors.");
  if (!isRideKind(session.kind)) return no("Only a ride can go indoors.");
  if (!isOutdoorRide(session)) return no("It's already an indoor ride.");
  if (!hasSmartTrainer) return no("Riding indoors needs a smart trainer: add yours in Settings.");
  return yes;
}

/** A fitness test is never swapped for another workout: it measures the FTP everything else is set from. */
export function anotherLikeThisAllowed(ctx: EngineContext, state: TrainingState, session: PlannedSession): Allowed {
  if (session.status !== "planned" || !isRideKind(session.kind)) return no("Only a planned ride can be swapped for another like it.");
  if (ctx.lib.template(templateIdOf(session.kind))?.test) return no("A fitness test stays as planned.");
  return shuffleSession(ctx, state, session.id).next ? yes : no("Nothing similar fits that day.");
}

export function strengthSwap(ctx: EngineContext, session: PlannedSession, week: TrainingWeek, profile: AthleteProfile): SessionActions["strength"] {
  if (!plansStrength(profile) || session.status !== "planned" || !isRideKind(session.kind)) return null;
  const phase: StrengthPhase = week.phase === "base" ? "foundation" : "maintenance";
  const strength = closestStrength(ctx.lib, session.plannedTSS, phase);
  return strength ? { option: `strength-${strength.id}`, templateID: strength.id, tss: estimatedTSS(strength) } : null;
}

function moveTargets(ctx: EngineContext, state: TrainingState, session: PlannedSession, week: TrainingWeek): SessionActions["moveTo"] {
  const cal = ctx.cal;
  const today = cal.startOfDay(ctx.now);
  return weekDays(ctx, week)
    .filter((day) => day >= today && !cal.isSameDay(day, session.date))
    .map((day) => {
      try {
        moveSession(ctx, session.id, day, week, state.profile, ctx.now, "");
        return { day: cal.day(day), ...yes };
      } catch (err) {
        if (!(err instanceof PlanEditError)) throw err;
        return { day: cal.day(day), ...no(err.message) };
      }
    });
}

/** By session id: what the planner allows on every planned session from today on. */
export function sessionActions(ctx: EngineContext, state: TrainingState): Record<string, SessionActions> {
  const today = ctx.cal.startOfDay(ctx.now);
  const out: Record<string, SessionActions> = {};
  for (const week of state.plan.weeks) {
    for (const session of week.sessions) {
      if (session.status !== "planned" || ctx.cal.startOfDay(session.date) < today) continue;
      out[session.id] = {
        moveTo: moveTargets(ctx, state, session, week),
        rideIndoors: rideIndoorsAllowed(session, state.profile.hasSmartTrainer),
        anotherLikeThis: anotherLikeThisAllowed(ctx, state, session),
        strength: strengthSwap(ctx, session, week, state.profile),
      };
    }
  }
  return out;
}
