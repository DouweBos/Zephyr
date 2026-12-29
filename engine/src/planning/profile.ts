// AthleteProfile's planning helpers (Athlete.swift): tests on or off and "Train my limiter"; check-ins and soreness are metrics' (readiness.ts).
import type { Instant } from "../core/calendar";
import type { EngineContext } from "../core/context";
import type { AthleteProfile, NudgeFocus } from "../core/models";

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
