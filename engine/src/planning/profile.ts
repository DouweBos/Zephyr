// AthleteProfile's planning helpers (Athlete.swift): tests on or off, "Train my limiter", check-ins and soreness.
import type { Instant } from "../core/calendar";
import type { EngineContext } from "../core/context";
import type { AthleteProfile, NudgeFocus } from "../core/models";
import type { Feeling, Soreness } from "./standins";

/** Whether the plan schedules fitness tests; unset means yes. */
export const includesTests = (profile: AthleteProfile): boolean => profile.plansTests ?? true;

/** The limiter's focus a week starting on `weekStart` leans towards: none when off or past its block. */
export function limiterOn(profile: AthleteProfile, weekStart: Instant): NudgeFocus | undefined {
  if (profile.trainsLimiter !== true) return undefined;
  if (profile.limiterUntil !== undefined && weekStart >= profile.limiterUntil) return undefined;
  return profile.limiterFocus;
}

/** Turns "Train my limiter" off once its block is over, with the note; `ended` says whether it did. */
export function endLimiterIfBlockOver(profile: AthleteProfile, today: Instant): { profile: AthleteProfile; ended: boolean } {
  if (profile.trainsLimiter !== true || profile.limiterUntil === undefined || !(today >= profile.limiterUntil)) {
    return { profile, ended: false };
  }
  const next = { ...profile, limiterEnded: true };
  delete next.trainsLimiter;
  delete next.limiterFocus;
  delete next.limiterUntil;
  return { profile: next, ended: true };
}

/** The day's check-in, 1 awful to 5 great. */
export function checkInFeeling(ctx: EngineContext, profile: AthleteProfile, date: Instant): Feeling | undefined {
  const raw = profile.checkIns?.[ctx.cal.day(date)];
  return raw !== undefined && raw >= 1 && raw <= 5 ? (raw as Feeling) : undefined;
}

function recordDaily(ctx: EngineContext, all: Record<string, number> | undefined, value: number, date: Instant) {
  const next: Record<string, number> = { ...(all ?? {}) };
  next[ctx.cal.day(date)] = value;
  const cutoff = ctx.cal.day(ctx.cal.addDays(date, -14));
  return Object.fromEntries(Object.entries(next).filter(([k]) => k >= cutoff));
}

/** Records today's check-in and drops ones older than two weeks. */
export function checkIn(ctx: EngineContext, profile: AthleteProfile, feeling: Feeling, date: Instant): AthleteProfile {
  return { ...profile, checkIns: recordDaily(ctx, profile.checkIns, feeling, date) };
}

/** The day's soreness answer, 1 not sore to 4 very sore. */
export function checkInSoreness(ctx: EngineContext, profile: AthleteProfile, date: Instant): Soreness | undefined {
  const raw = profile.soreness?.[ctx.cal.day(date)];
  return raw !== undefined && raw >= 1 && raw <= 4 ? (raw as Soreness) : undefined;
}

/** Records today's soreness answer and drops ones older than two weeks. */
export function recordSoreness(ctx: EngineContext, profile: AthleteProfile, answer: Soreness, date: Instant): AthleteProfile {
  return { ...profile, soreness: recordDaily(ctx, profile.soreness, answer, date) };
}
