// Edits a rider asks for outside the weekly replan (PlanEdits.swift, spec/engine/replanning.md): skip a session, move
// it within its week, or put a workout on a day, each within the week planner's own rules.
import type { Instant } from "../core/calendar";
import type { EngineContext } from "../core/context";
import type { AthleteProfile, PlannedSession, SessionSwap, TrainingWeek, WorkoutTemplate } from "../core/models";
import { isKeyCategory } from "../core/models";
import { durationMinutes, tss } from "../library/workout";
import { applyCustomSwap, customSwapPreview, type SwapWarning } from "./customSwap";
import { clone, isRideKind, newSession, rideKind, sortByDate, weekContains, WEEKDAY_TITLES } from "./plan";
import { sessionName } from "./replanner";

export type PlanEditErrorKind =
  | { kind: "notPlanned"; name: string }
  | { kind: "notThisWeek" }
  | { kind: "inThePast" }
  | { kind: "hardDaysBackToBack"; neighbour: string }
  | { kind: "noTime"; minutes: number; weekday: number }
  | { kind: "unknownWorkout" };

function describe(e: PlanEditErrorKind): string {
  switch (e.kind) {
    case "notPlanned":
      return `${e.name} isn't planned any more, so it can't change.`;
    case "notThisWeek":
      return "A session moves within its own week; the weeks after it are planned afresh.";
    case "inThePast":
      return "That day has gone.";
    case "hardDaysBackToBack":
      return `${e.neighbour} is the day next to it: the plan never puts two hard days back to back.`;
    case "noTime":
      return `There are only ${e.minutes} min free on ${WEEKDAY_TITLES[e.weekday - 1]}s.`;
    case "unknownWorkout":
      return "There's no workout with that id in the library or your workouts.";
  }
}

/** Why the planner refused an edit, in a sentence the rider understands. */
export class PlanEditError extends Error {
  constructor(readonly reason: PlanEditErrorKind) {
    super(describe(reason));
  }
}

/** Skipping keeps the session in the week, marked skipped, so it shows and its load leaves the week's total. */
export function skipSession(ctx: EngineContext, sessionID: string, week: TrainingWeek, reason: string): TrainingWeek {
  const next = clone(week);
  const s = next.sessions.find((x) => x.id === sessionID);
  if (!s) throw new PlanEditError({ kind: "notThisWeek" });
  if (s.status !== "planned") throw new PlanEditError({ kind: "notPlanned", name: sessionName(ctx, s) });
  s.status = "skipped";
  s.note = reason === "" ? "Skipped" : `Skipped: ${reason}`;
  return next;
}

/** Trades places with whatever is planned on `day`, as a weather move does, recorded so revert puts both back. */
export function moveSession(
  ctx: EngineContext,
  sessionID: string,
  day: Instant,
  week: TrainingWeek,
  profile: AthleteProfile,
  today: Instant,
  reason: string,
): TrainingWeek {
  const cal = ctx.cal;
  const next = clone(week);
  const index = next.sessions.findIndex((x) => x.id === sessionID);
  if (index < 0) throw new PlanEditError({ kind: "notThisWeek" });
  const session = { ...next.sessions[index]! };
  if (session.status !== "planned") throw new PlanEditError({ kind: "notPlanned", name: sessionName(ctx, session) });
  if (!weekContains(ctx, next, day)) throw new PlanEditError({ kind: "notThisWeek" });
  const target = cal.startOfDay(day);
  if (!(target >= cal.startOfDay(today))) throw new PlanEditError({ kind: "inThePast" });
  const others = next.sessions.filter((s) => s.id !== sessionID && s.status !== "skipped" && s.status !== "missed");
  const displaced = new Set(others.filter((s) => cal.isSameDay(s.date, target) && s.status === "planned").map((s) => s.id));
  if (session.isKey) {
    for (const offset of [-1, 1]) {
      const neighbourDay = cal.addDays(target, offset);
      if (cal.isSameDay(neighbourDay, session.date)) continue;
      const neighbour = others.find((s) => s.isKey && cal.isSameDay(s.date, neighbourDay));
      if (neighbour) throw new PlanEditError({ kind: "hardDaysBackToBack", neighbour: sessionName(ctx, neighbour) });
    }
  }
  const weekday = cal.weekday(target);
  const minutes = profile.availability[String(weekday)] ?? 0;
  if (!(minutes >= session.durationMinutes)) throw new PlanEditError({ kind: "noTime", minutes, weekday });
  const group = ctx.newId();
  const record = (moved: PlannedSession): SessionSwap => ({
    kind: "move",
    groupID: group,
    originalKind: moved.kind,
    originalDate: moved.date,
    originalTSS: moved.plannedTSS,
    originalMinutes: moved.durationMinutes,
    reason,
    at: ctx.now,
  });
  for (const other of next.sessions) {
    if (!displaced.has(other.id)) continue;
    other.swap = record(other);
    other.date = cal.startOfDay(session.date);
  }
  next.sessions[index]!.swap = record(session);
  next.sessions[index]!.date = target;
  sortByDate(next.sessions, (s) => s.date);
  return next;
}

/** Puts `template` on `day`: in place of the day's planned ride (as a custom swap), or as a new session. */
export function scheduleWorkout(
  ctx: EngineContext,
  template: WorkoutTemplate,
  day: Instant,
  week: TrainingWeek,
  profile: AthleteProfile,
  today: Instant,
): { week: TrainingWeek; sessionID: string; warnings: SwapWarning[] } {
  const cal = ctx.cal;
  if (!weekContains(ctx, week, day)) throw new PlanEditError({ kind: "notThisWeek" });
  const target = cal.startOfDay(day);
  if (!(target >= cal.startOfDay(today))) throw new PlanEditError({ kind: "inThePast" });
  const ride = week.sessions.find((s) => cal.isSameDay(s.date, target) && s.status === "planned" && isRideKind(s.kind));
  if (ride) {
    const preview = customSwapPreview(ctx, template, ride, week, profile);
    return { week: applyCustomSwap(ctx, template, ride.id, week, profile), sessionID: ride.id, warnings: preview.warnings };
  }
  const variant = profile.hasSmartTrainer ? "indoor" : "outdoor";
  const session = newSession(ctx, {
    date: target,
    kind: rideKind(template.id, variant),
    plannedTSS: tss(template, variant),
    durationMinutes: durationMinutes(template, variant),
    isKey: isKeyCategory(template.category),
    note: "Added by you",
  });
  const next = clone(week);
  next.sessions.push(session);
  sortByDate(next.sessions, (s) => s.date);
  const preview = customSwapPreview(ctx, template, session, next, profile);
  return { week: next, sessionID: session.id, warnings: preview.warnings };
}
