// Breaks off the bike and the return ramp after them (PlanBreak.swift).
import type { Instant } from "../core/calendar";
import type { EngineContext } from "../core/context";
import type { AthleteProfile, BreakReason, ComebackBreak, PlanBreak } from "../core/models";

export const BREAK_PHRASES: Record<BreakReason, string> = { sick: "sick", injured: "injured", travelling: "away" };
export const BREAK_TITLES: Record<BreakReason, string> = { sick: "Sick", injured: "Injured", travelling: "Travelling" };

/** How long ended breaks are kept: past the readiness baselines' 35 days and any return ramp. */
export const BREAK_MEMORY_DAYS = 42;

export function breakContains(ctx: EngineContext, spell: PlanBreak, date: Instant): boolean {
  const day = ctx.cal.startOfDay(date);
  return day >= spell.start && (spell.end === undefined || day < spell.end);
}

/** Days off, up to `today` while it lasts. */
export function breakDaysOff(ctx: EngineContext, spell: PlanBreak, today: Instant): number {
  return Math.max(0, ctx.cal.daysBetween(spell.start, spell.end ?? ctx.cal.startOfDay(today)));
}

/** The easing back in after a break: load climbs back over as many days as were missed; the first half stays easy. */
export interface ReturnRamp {
  start: Instant;
  daysOff: number;
}

export const RETURN_RAMP_MINIMUM_DAYS_OFF = 3;
export const RETURN_RAMP_MAXIMUM_DAYS = 21;

export const rampLength = (ramp: ReturnRamp): number => Math.min(ramp.daysOff, RETURN_RAMP_MAXIMUM_DAYS);

export function rampStartShare(ramp: ReturnRamp): number {
  if (ramp.daysOff <= 7) return 0.7;
  if (ramp.daysOff <= 14) return 0.6;
  return 0.5;
}

export function rampShare(ctx: EngineContext, ramp: ReturnRamp, day: Instant): number | undefined {
  const offset = ctx.cal.daysBetween(ramp.start, ctx.cal.startOfDay(day));
  const length = rampLength(ramp);
  if (!(offset >= 0 && offset < length)) return undefined;
  const start = rampStartShare(ramp);
  return start + ((1 - start) * offset) / length;
}

export function rampIsEasy(ctx: EngineContext, ramp: ReturnRamp, day: Instant): boolean {
  const offset = ctx.cal.daysBetween(ramp.start, ctx.cal.startOfDay(day));
  return offset >= 0 && offset < Math.trunc((rampLength(ramp) + 1) / 2);
}

export function rampScaled(ctx: EngineContext, ramp: ReturnRamp, target: number, weekStart: Instant): number {
  let total = 0;
  for (let d = 0; d < 7; d++) total += rampShare(ctx, ramp, ctx.cal.addDays(weekStart, d)) ?? 1;
  const mean = total / 7;
  const x = target * mean;
  return x < 0 ? -Math.round(-x) : Math.round(x);
}

export function rampCovers(ctx: EngineContext, ramp: ReturnRamp, weekStart: Instant): boolean {
  for (let d = 0; d < 7; d++) if (rampShare(ctx, ramp, ctx.cal.addDays(weekStart, d)) !== undefined) return true;
  return false;
}

export function activeBreak(ctx: EngineContext, profile: AthleteProfile, date: Instant): PlanBreak | undefined {
  const all = profile.breaks ?? [];
  for (let i = all.length - 1; i >= 0; i--) if (breakContains(ctx, all[i]!, date)) return all[i];
  return undefined;
}

export function ongoingBreak(profile: AthleteProfile): PlanBreak | undefined {
  const all = profile.breaks ?? [];
  for (let i = all.length - 1; i >= 0; i--) if (all[i]!.end === undefined) return all[i];
  return undefined;
}

function pruned(ctx: EngineContext, all: PlanBreak[], today: Instant): PlanBreak[] {
  const cutoff = ctx.cal.addDays(ctx.cal.startOfDay(today), -BREAK_MEMORY_DAYS);
  return all.filter((b) => b.end === undefined || b.end >= cutoff);
}

/** Starts a break today; one already running keeps going under the new reason. */
export function startBreak(ctx: EngineContext, profile: AthleteProfile, reason: BreakReason, date: Instant): AthleteProfile {
  const all = (profile.breaks ?? []).map((b) => ({ ...b }));
  let index = -1;
  for (let i = all.length - 1; i >= 0; i--) if (all[i]!.end === undefined) { index = i; break; }
  if (index >= 0) all[index]!.reason = reason;
  else all.push({ reason, start: ctx.cal.startOfDay(date) });
  return { ...profile, breaks: pruned(ctx, all, date) };
}

/** Ends the ongoing break today. One started today is dropped: nothing was missed. */
export function endBreak(ctx: EngineContext, profile: AthleteProfile, date: Instant): AthleteProfile {
  if (!profile.breaks) return profile;
  const all = profile.breaks.map((b) => ({ ...b }));
  let index = -1;
  for (let i = all.length - 1; i >= 0; i--) if (all[i]!.end === undefined) { index = i; break; }
  if (index < 0) return profile;
  const today = ctx.cal.startOfDay(date);
  if (all[index]!.start >= today) all.splice(index, 1);
  else all[index]!.end = today;
  const kept = pruned(ctx, all, date);
  const next = { ...profile };
  if (kept.length === 0) delete next.breaks;
  else next.breaks = kept;
  return next;
}

/** The days the rider marked off, as `YYYY-MM-DD`, up to `today`, sorted. */
export function breakDays(ctx: EngineContext, profile: AthleteProfile, today: Instant): string[] {
  const last = ctx.cal.startOfDay(today);
  const days = new Set<string>();
  for (const spell of profile.breaks ?? []) {
    let day = spell.start;
    while (day <= last && breakContains(ctx, spell, day)) {
      days.add(ctx.cal.day(day));
      day = ctx.cal.addDays(day, 1);
    }
  }
  return [...days].sort();
}

/** The ramp after the most recent break that ended; undefined when none did or it was too short to need one. */
export function returnRamp(ctx: EngineContext, profile: AthleteProfile): ReturnRamp | undefined {
  const all = profile.breaks ?? [];
  let last: PlanBreak | undefined;
  for (let i = all.length - 1; i >= 0; i--) if (all[i]!.end !== undefined) { last = all[i]; break; }
  if (!last || last.end === undefined) return undefined;
  const ramp = { start: last.end, daysOff: breakDaysOff(ctx, last, last.end) };
  return ramp.daysOff >= RETURN_RAMP_MINIMUM_DAYS_OFF ? ramp : undefined;
}

/** TSS an hour of weekly hours a comeback starts from with no history. */
export const COMEBACK_STARTING_TSS_PER_HOUR: Record<ComebackBreak, number> = {
  underAMonth: 38,
  oneToThreeMonths: 35,
  overThreeMonths: 30,
};
