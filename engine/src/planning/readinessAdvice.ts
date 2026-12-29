// What readiness suggests for today's plan (ReadinessAdvice.swift, spec/engine/readiness.md and zone-nudges.md).
// Suggestions only: nothing here changes the week until the rider accepts.
import type { Instant } from "../core/calendar";
import type { EngineContext } from "../core/context";
import type { AthleteProfile, PlannedSession, RideVariant, TrainingWeek, WorkoutTemplate } from "../core/models";
import { int } from "../core/swift";
import { durationMinutes, tss } from "../library/workout";
import { activeBreak, rampShare, returnRamp } from "./breaks";
import { clone, isRideKind, rideKind, sessionsOn, templateIdOf, variantOf, WEEKDAY_TITLES } from "./plan";
import { checkInFeeling } from "./profile";
import { type ReplanChange, reschedule, sessionName } from "./replanner";
import { FEELING, type Feeling, type ReadinessLevel } from "./standins";
import { pick } from "./weekPlanner";

/** Moving today's quality session later this week, offered when readiness is low; `day` undefined when only easing. */
export interface ReadinessMove {
  session: PlannedSession;
  day?: Instant;
}

export function readinessMoveMessage(ctx: EngineContext, move: ReadinessMove): string {
  const name = sessionName(ctx, move.session);
  if (move.day === undefined) return `Readiness is low today. An easy spin instead of ${name} will do more.`;
  return `Readiness is low today. Move ${name} to ${WEEKDAY_TITLES[ctx.cal.weekday(move.day) - 1]} and spin easy today?`;
}

/** A longer easy ride today, offered on a fresh check-in. */
export interface AddedLoad {
  session: PlannedSession;
  template: WorkoutTemplate;
  variant: RideVariant;
}

export const addedExtraMinutes = (added: AddedLoad): number =>
  durationMinutes(added.template, added.variant) - added.session.durationMinutes;

export const addedLoadMessage = (added: AddedLoad): string =>
  `Feeling great and ready: make today's ride ${addedExtraMinutes(added)} minutes longer?`;

/** Low readiness on a quality day: where the session would go if the rider agrees (the tired replan does the move). */
export function readinessMove(
  ctx: EngineContext,
  week: TrainingWeek,
  today: Instant,
  readiness: ReadinessLevel | undefined,
  profile: AthleteProfile,
): ReadinessMove | undefined {
  if (readiness !== "recover") return undefined;
  const todayStart = ctx.cal.startOfDay(today);
  const session = week.sessions.find((s) => s.status === "planned" && s.isKey && ctx.cal.isSameDay(s.date, todayStart));
  if (!session) return undefined;
  const trial = clone(week);
  const moved = reschedule(ctx, session, trial, ctx.cal.addDays(todayStart, 1), profile);
  const day = trial.sessions.find((s) => s.id === moved)?.date;
  return day === undefined ? { session } : { session, day };
}

export const ADDED_MINUTES_CAP = 20;
export const ADDED_SHARE_CAP = 0.25;

/** A "Great" check-in on a ready day: today's endurance ride at its next length up, within the day's time. */
export function addedLoad(
  ctx: EngineContext,
  week: TrainingWeek,
  today: Instant,
  feeling: Feeling | undefined,
  readiness: ReadinessLevel | undefined,
  profile: AthleteProfile,
): AddedLoad | undefined {
  const cal = ctx.cal;
  const ramp = returnRamp(ctx, profile);
  if (
    feeling !== FEELING.great ||
    readiness !== "ready" ||
    week.phase === "recovery" ||
    (ramp && rampShare(ctx, ramp, today) !== undefined) ||
    activeBreak(ctx, profile, today) !== undefined
  ) {
    return undefined;
  }
  const todayStart = cal.startOfDay(today);
  const tomorrow = cal.addDays(todayStart, 1);
  if (week.sessions.some((s) => s.isKey && s.status === "planned" && cal.isSameDay(s.date, tomorrow))) return undefined;
  const session = week.sessions.find(
    (s) => s.status === "planned" && !s.isKey && isRideKind(s.kind) && cal.isSameDay(s.date, todayStart),
  );
  if (!session) return undefined;
  const current = ctx.lib.template(templateIdOf(session.kind));
  const variant = variantOf(session.kind);
  if (!current || current.category !== "endurance" || variant === undefined) return undefined;
  let others = 0;
  for (const s of sessionsOn(ctx, week, todayStart)) if (s.id !== session.id) others += s.durationMinutes;
  const room = (profile.availability[String(cal.weekday(todayStart))] ?? 0) - others;
  const cap = Math.min(ADDED_MINUTES_CAP, int(session.durationMinutes * ADDED_SHARE_CAP));
  let longer: WorkoutTemplate | undefined;
  for (const t of ctx.lib.lengths(current.family)) {
    const minutes = durationMinutes(t, variant);
    if (!(minutes > session.durationMinutes && minutes - session.durationMinutes <= cap && minutes <= room)) continue;
    if (!longer || durationMinutes(longer, variant) < minutes) longer = t;
  }
  return longer ? { session, template: longer, variant } : undefined;
}

/** The week with the longer ride in, once the rider says yes. */
export function applyAddedLoad(added: AddedLoad, week: TrainingWeek): TrainingWeek {
  const next = clone(week);
  const s = next.sessions.find((x) => x.id === added.session.id);
  if (!s) return next;
  s.kind = rideKind(added.template.id, added.variant);
  s.durationMinutes = durationMinutes(added.template, added.variant);
  s.plannedTSS = tss(added.template, added.variant);
  s.note = "Longer: you felt great";
  return next;
}

/** Days harder nudges stay paused after a tired check-in or low readiness. */
export const HARDER_NUDGE_PAUSE_DAYS = 3;
export const HARDER_PAUSED_NOTE = "Harder sessions paused for a few days";

/** Whether harder nudges are paused on `day`: a tired or awful check-in, or low readiness, on it or the two days before. */
export function harderNudgesPaused(
  ctx: EngineContext,
  day: Instant,
  profile: AthleteProfile,
  lowReadiness: Instant | undefined,
): boolean {
  for (let back = 0; back < HARDER_NUDGE_PAUSE_DAYS; back++) {
    const earlier = ctx.cal.addDays(ctx.cal.startOfDay(day), -back);
    const feeling = checkInFeeling(ctx, profile, earlier);
    const tired = feeling !== undefined && feeling <= FEELING.tired;
    if (tired || (lowReadiness !== undefined && ctx.cal.isSameDay(lowReadiness, earlier))) return true;
  }
  return false;
}

/** Puts the un-nudged pick back for sessions a "how hard" nudge made harder, while paused. Mutates `week`. */
export function pauseHarderNudges(
  ctx: EngineContext,
  week: TrainingWeek,
  today: Instant,
  profile: AthleteProfile,
  lowReadiness: Instant | undefined,
): ReplanChange[] {
  const todayStart = ctx.cal.startOfDay(today);
  const changes: ReplanChange[] = [];
  for (const s of week.sessions) {
    const session = { ...s };
    if (!(session.nudgedHarder === true && session.status === "planned" && session.date >= todayStart)) continue;
    if (!harderNudgesPaused(ctx, session.date, profile, lowReadiness)) continue;
    const template = ctx.lib.template(templateIdOf(session.kind));
    const variant = variantOf(session.kind);
    if (!template || variant === undefined) continue;
    const calmer = pick(
      ctx,
      template.category,
      session.durationMinutes + 10,
      session.durationMinutes,
      variant,
      ctx.cal.ymd(session.date).day,
      new Set(),
    );
    if (!calmer) continue;
    s.kind = rideKind(calmer.id, variant);
    s.durationMinutes = durationMinutes(calmer, variant);
    s.plannedTSS = tss(calmer, variant);
    delete s.nudgedHarder;
    s.note = HARDER_PAUSED_NOTE;
    changes.push({ sessionID: session.id, message: `Harder ${sessionName(ctx, session)} eased while you recover.` });
  }
  return changes;
}
