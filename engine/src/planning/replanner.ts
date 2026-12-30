// Reshuffles the rest of the week after missed, extra, overdone or cut-short rides, tired days and breaks
// (spec/engine/replanning.md), ported from Replanner.swift. Completed sessions are never touched.
import type { Instant } from "../core/calendar";
import { addSeconds } from "../core/calendar";
import type { EngineContext } from "../core/context";
import type { Activity, AthleteProfile, BreakReason, PlannedSession, TrainingWeek } from "../core/models";
import { durationMinutes, tss } from "../library/workout";
import { activeBreak, BREAK_PHRASES } from "./breaks";
import { clone, isRideKind, isStrengthKind, rideKind, sortByDate, templateIdOf, variantOf, weekContains, weekDays, weekdayTitle } from "./plan";
import { pauseHarderNudges } from "./readinessAdvice";
import type { ReadinessLevel } from "../metrics/readiness";

/** One thing the replan changed, explained for the rider. */
export interface ReplanChange {
  sessionID?: string;
  message: string;
}

export interface ReplanOptions {
  tired?: boolean;
  readiness?: ReadinessLevel;
}

/** How a ride did against the session it completed, as the week answers it. */
export type Verdict = "asPlanned" | "overdone" | "cutShort";

/** A planned ride at this share of its planned load or more, hard or long enough to need recovery, eases tomorrow. */
export const OVERDONE_SHARE = 1.5;
/** A quality session ridden at under this share of its planned load is ridden again later in the week. */
export const CUT_SHORT_SHARE = 0.5;
export const CUT_SHORT_NOTE = "Cut short";

export function pausedNote(reason: BreakReason): string {
  return `Paused while you're ${BREAK_PHRASES[reason]}`;
}

export function replan(
  ctx: EngineContext,
  input: TrainingWeek,
  activities: readonly Activity[],
  today: Instant,
  profile: AthleteProfile,
  options: ReplanOptions = {},
): { week: TrainingWeek; changes: ReplanChange[] } {
  const cal = ctx.cal;
  const week = clone(input);
  const changes: ReplanChange[] = [];
  const todayStart = cal.startOfDay(today);
  const inWeek = activities.filter((a) => weekContains(ctx, week, a.startDate));

  const { matched, unmatched } = match(ctx, inWeek, week);

  const paused = pauseForBreaks(ctx, week, profile);
  if (paused) changes.push(paused);

  releaseDeleted(week, activities);
  for (const s of week.sessions) if (s.status === "planned" && s.date < todayStart) s.status = "missed";

  const overdone: Activity[] = [];
  const freeRides: Activity[] = [];
  for (const { activity, session } of matched) {
    if (!(isRideKind(session.kind) && activity.strength === undefined)) continue;
    const v = verdict(activity, session);
    const free = v !== "overdone" ? freePart(activity, session) : undefined;
    if (free && needsRecovery(free)) freeRides.push(free);
    if (v === "overdone") overdone.push(activity);
    else if (v === "cutShort" && session.note?.startsWith(CUT_SHORT_NOTE) !== true) {
      const moved = reschedule(ctx, session, week, cal.startOfDay(activity.startDate), profile);
      if (moved !== undefined) {
        const target = week.sessions.find((s) => s.id === session.id);
        if (target) target.note = CUT_SHORT_NOTE;
        changes.push({ sessionID: moved, message: `${sessionName(ctx, session)} was cut short, so it's on again later this week.` });
      }
    }
  }

  const heavy: [Activity, string][] = [
    ...unmatched.filter(needsRecovery).map((a): [Activity, string] => [a, "extra ride"]),
    ...overdone.map((a): [Activity, string] => [a, "hard ride"]),
    ...freeRides.map((a): [Activity, string] => [a, "long ride"]),
  ];
  for (const [extra, what] of heavy) {
    const day = cal.startOfDay(extra.startDate);
    const tomorrow = cal.addDays(day, 1);
    if (!(tomorrow >= todayStart)) continue;
    const count = week.sessions.length;
    for (let index = 0; index < count; index++) {
      const s = week.sessions[index]!;
      if (!(cal.isSameDay(s.date, tomorrow) && s.status === "planned" && isRideKind(s.kind))) continue;
      const session = { ...s };
      if (session.isKey) {
        const moved = reschedule(ctx, session, week, tomorrow, profile);
        if (moved !== undefined) changes.push({ sessionID: moved, message: `Moved ${sessionName(ctx, session)} after your ${what}.` });
      }
      makeEasy(ctx, week.sessions[index]!, `Easier after your ${what}`);
      changes.push({ sessionID: session.id, message: `Tomorrow is easier after your ${what}.` });
    }
  }

  // Swift iterates a copy of the sessions as they were before the loop.
  for (const session of week.sessions.map((s) => ({ ...s }))) {
    if (!(session.status === "missed" && session.isKey && session.note?.startsWith("Rescheduled") !== true)) continue;
    const newID = reschedule(ctx, session, week, addSeconds(todayStart, -1), profile);
    if (newID === undefined) continue;
    const target = week.sessions.find((s) => s.id === session.id);
    if (target) target.note = "Rescheduled";
    changes.push({ sessionID: newID, message: `Moved missed ${sessionName(ctx, session)} to later this week.` });
  }

  if (options.tired) {
    const index = week.sessions.findIndex((s) => s.status === "planned" && s.isKey && cal.isSameDay(s.date, todayStart));
    if (index >= 0) {
      const session = { ...week.sessions[index]! };
      const moved = reschedule(ctx, session, week, cal.addDays(todayStart, 1), profile);
      const target = week.sessions.find((s) => s.id === session.id);
      if (target) makeEasy(ctx, target, "Taking it easy today");
      changes.push({
        sessionID: session.id,
        message: moved === undefined ? "Today is an easy spin instead." : `Today is easy; ${sessionName(ctx, session)} moved later this week.`,
      });
    }
  }

  changes.push(...pauseHarderNudges(ctx, week, today, profile, options.readiness === "recover" ? today : undefined));
  return { week, changes };
}

/**
 * A session whose ride was deleted is open again. One cut short already has its copy later in the week, so it's marked
 * rescheduled rather than moved a second time.
 */
export function releaseDeleted(week: TrainingWeek, activities: readonly Activity[]): void {
  const known = new Set(activities.map((a) => a.id));
  for (const s of week.sessions) {
    if (s.status !== "completed" || s.activityID === undefined || known.has(s.activityID)) continue;
    const cutShort = s.note?.startsWith(CUT_SHORT_NOTE) === true;
    s.status = "planned";
    delete s.activityID;
    if (cutShort) s.note = "Rescheduled";
    else if (s.note?.startsWith("Ridden as ")) delete s.note;
  }
}

/** Each activity completes at most one session: the one it was ridden for (any day this week), else one that day. */
export function match(
  ctx: EngineContext,
  activities: readonly Activity[],
  week: TrainingWeek,
): { matched: { activity: Activity; session: PlannedSession }[]; unmatched: Activity[] } {
  const unmatched: Activity[] = [];
  const matched: { activity: Activity; session: PlannedSession }[] = [];
  const sorted = [...activities];
  sortByDate(sorted, (a) => a.startDate);
  for (const activity of sorted) {
    const open = week.sessions.filter(
      (s) =>
        s.activityID === undefined &&
        s.status !== "completed" &&
        (activity.sport === "strength" ? isStrengthKind(s.kind) : isRideKind(s.kind)),
    );
    const planned = open.find((s) => s.id === activity.plannedSessionID);
    const target = planned ?? open.find((s) => ctx.cal.isSameDay(s.date, activity.startDate));
    if (target) {
      target.status = "completed";
      target.activityID = activity.id;
      if (activity.eventResult) target.note = `Ridden as ${activity.eventResult.name}`;
      matched.push({ activity, session: { ...target } });
    } else {
      const done = week.sessions.find((s) => s.activityID === activity.id);
      if (done) matched.push({ activity, session: { ...done } });
      else unmatched.push(activity);
    }
  }
  return { matched, unmatched };
}

/** A break pauses the plan: its days' sessions are skipped, not missed. */
export function pauseForBreaks(ctx: EngineContext, week: TrainingWeek, profile: AthleteProfile): ReplanChange | undefined {
  let pausedFor: BreakReason | undefined;
  for (const s of week.sessions) {
    if (s.status !== "planned") continue;
    const spell = activeBreak(ctx, profile, s.date);
    if (!spell) continue;
    s.status = "skipped";
    s.note = pausedNote(spell.reason);
    pausedFor = spell.reason;
  }
  return pausedFor === undefined ? undefined : { message: `Your plan is paused while you're ${BREAK_PHRASES[pausedFor]}.` };
}

/**
 * Puts a copy of `session` on the first day after `after` with room and no hard day either side, replacing an easy
 * ride there. Mutates `week`; returns the new session's id.
 */
export function reschedule(
  ctx: EngineContext,
  session: PlannedSession,
  week: TrainingWeek,
  after: Instant,
  profile: AthleteProfile,
): string | undefined {
  const cal = ctx.cal;
  for (const day of weekDays(ctx, week)) {
    if (!(day > after)) continue;
    const minutes = profile.availability[String(cal.weekday(day))] ?? 0;
    if (!(minutes >= session.durationMinutes) || activeBreak(ctx, profile, day) !== undefined) continue;
    const neighbours = [-1, 0, 1].map((d) => cal.addDays(day, d));
    const clash = week.sessions.some(
      (other) =>
        other.id !== session.id &&
        other.isKey &&
        other.status !== "skipped" &&
        other.status !== "missed" &&
        neighbours.some((n) => cal.isSameDay(other.date, n)),
    );
    if (clash) continue;
    for (const s of week.sessions) {
      if (cal.isSameDay(s.date, day) && s.status === "planned" && isRideKind(s.kind)) {
        s.status = "skipped";
        s.note = `Made room for ${sessionName(ctx, session)}`;
      }
    }
    const copy: PlannedSession = clone(session);
    copy.id = ctx.newId();
    copy.date = cal.startOfDay(day);
    copy.status = "planned";
    delete copy.activityID;
    copy.note = `Moved from ${weekdayTitle(ctx, session.date)}`;
    week.sessions.push(copy);
    sortByDate(week.sessions, (s) => s.date);
    return copy.id;
  }
  return undefined;
}

/** The verdict the replan acts on; a workout started or dropped mid-ride is judged on its own part. */
export function verdict(activity: Activity, session: PlannedSession): Verdict {
  const load = activity.sessionTSS ?? activity.tss ?? 0;
  if (load >= overdoneReference(session) * OVERDONE_SHARE && needsRecovery(activity)) return "overdone";
  if (activity.eventResult?.kind === "race" && !session.isKey && needsRecovery(activity)) return "overdone";
  if (session.isKey && load < session.plannedTSS * CUT_SHORT_SHARE) return "cutShort";
  return "asPlanned";
}

/** The free riding round the workout in a ride that was more than it, as an unplanned ride. */
export function freePart(activity: Activity, session: PlannedSession): Activity | undefined {
  const part = activity.sessionTSS;
  const total = activity.tss;
  if (part === undefined || total === undefined || !(total > part)) return undefined;
  const seconds = (activity.movingSec ?? activity.durationSec) - session.durationMinutes * 60;
  if (!(seconds > 0)) return undefined;
  const free: Activity = { ...activity, tss: total - part, durationSec: seconds };
  delete free.sessionTSS;
  delete free.movingSec;
  return free;
}

/** A custom workout swapped in is judged against the lighter of it and the session the week was planned around. */
export function overdoneReference(session: PlannedSession): number {
  const swap = session.swap;
  if (!swap || swap.kind !== "custom") return session.plannedTSS;
  return Math.min(session.plannedTSS, swap.originalTSS);
}

/** Threshold work and above needs 24–48 h; easy riding is back within a day unless it was a very long one. */
export function needsRecovery(activity: Activity): boolean {
  const load = activity.tss;
  if (activity.strength !== undefined || load === undefined || !(load > 0)) return false;
  const hours = (activity.movingSec ?? activity.durationSec) / 3600;
  const intensity = hours > 0 ? Math.sqrt(load / hours / 100) : 0;
  return load >= 100 || (intensity >= 0.85 && load >= 30);
}

/** Turns a session into the recovery ride closest to its length (30–60 min). Mutates it. */
export function makeEasy(ctx: EngineContext, session: PlannedSession, note: string): void {
  const minutes = Math.max(30, Math.min(session.durationMinutes, 60));
  let template;
  for (const t of ctx.lib.lengths("rec")) {
    if (!template || Math.abs(durationMinutes(t) - minutes) < Math.abs(durationMinutes(template) - minutes)) template = t;
  }
  if (!template) return;
  const variant = variantOf(session.kind) ?? "outdoor";
  session.kind = rideKind(template.id, variant);
  session.durationMinutes = durationMinutes(template, variant);
  session.plannedTSS = tss(template, variant);
  session.isKey = false;
  session.note = note;
}

export function sessionName(ctx: EngineContext, session: PlannedSession): string {
  const id = templateIdOf(session.kind);
  return isRideKind(session.kind)
    ? (ctx.lib.template(id)?.name ?? "the session")
    : (ctx.lib.strengthSession(id)?.name ?? "strength");
}
