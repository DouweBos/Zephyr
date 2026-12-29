// How ready the rider is to train today (spec/engine/readiness.md), ported from Readiness.swift and the check-in
// helpers on AthleteProfile: training load and, when given, how they feel and Health markers against their baseline.
import type { EngineContext } from "../core/context";
import type { AthleteProfile, DayString, HealthMarker, Instant } from "../core/models";
import { int, round } from "../core/swift";
import type { FitnessPoint } from "./fitness";
import { HEALTH_MARKER_TITLES, isStrain, markerDetail } from "./health";

/** How the rider says they feel today, as the raw Int Swift encodes: awful 1 … great 5. */
export type Feeling = 1 | 2 | 3 | 4 | 5;
export const FEELING = { awful: 1, tired: 2, okay: 3, good: 4, great: 5 } as const;
export const FEELINGS: readonly Feeling[] = [1, 2, 3, 4, 5];
export const FEELING_TITLES: Record<Feeling, string> = { 1: "Awful", 2: "Tired", 3: "OK", 4: "Good", 5: "Great" };
/** Weighted so a bad day outweighs good form. */
export const FEELING_POINTS: Record<Feeling, number> = { 1: -25, 2: -12, 3: 0, 4: 5, 5: 10 };

/** How sore the rider's legs are: not sore 1 … very sore 4. */
export type Soreness = 1 | 2 | 3 | 4;
export const SORENESS = { notSore: 1, light: 2, sore: 3, verySore: 4 } as const;
export const SORENESSES: readonly Soreness[] = [1, 2, 3, 4];
export const SORENESS_TITLES: Record<Soreness, string> = { 1: "Not sore", 2: "A little", 3: "Sore", 4: "Very sore" };
export const SORENESS_POINTS: Record<Soreness, number> = { 1: 0, 2: -2, 3: -6, 4: -12 };

export type ReadinessLevel = "ready" | "steady" | "recover";

/** One reason the score moved, in points. */
export interface ReadinessFactor {
  title: string;
  detail: string;
  points: number;
}

export interface Readiness {
  /** 0–100. */
  score: number;
  level: ReadinessLevel;
  factors: ReadinessFactor[];
  feeling?: Feeling;
  soreness?: Soreness;
  /** The health markers that went in, each with its factor among `factors`. */
  health: HealthMarker[];
}

export const READINESS = {
  baseline: 75,
  formWeight: 1.2,
  readyFrom: 70,
  steadyFrom: 50,
  lowHRV: -8,
  raisedRestingHR: -3,
  shortSleep: -5,
  shortishSleep: -2,
  shortNightInARow: -1,
  shortNightsExtraCap: -3,
  healthCap: -16,
} as const;

/** Needs two weeks of history and some fitness; undefined means not enough to say. */
export function assessReadiness(
  points: readonly FitnessPoint[],
  feeling?: Feeling,
  soreness?: Soreness,
  health: readonly HealthMarker[] = [],
): Readiness | undefined {
  const today = points[points.length - 1];
  if (points.length < 14 || !today || !(today.fitness >= 3)) return undefined;
  const yesterday = points[points.length - 2]!;
  const factors: ReadinessFactor[] = [];
  const w = READINESS.formWeight;
  const form = int(round(Math.min(Math.max(today.form, -45 / w), 20 / w) * w));
  factors.push({ title: "Form", detail: `${today.form >= 0 ? "+" : ""}${int(round(today.form))} TSB`, points: form });
  if (feeling !== undefined) factors.push({ title: "Feeling", detail: FEELING_TITLES[feeling], points: FEELING_POINTS[feeling] });
  if (soreness !== undefined) factors.push({ title: "Soreness", detail: SORENESS_TITLES[soreness], points: SORENESS_POINTS[soreness] });
  factors.push(...readinessHealthFactors(health, feeling, soreness));
  if (yesterday.tss > Math.max(yesterday.fitness * 1.5, 80)) {
    factors.push({ title: "Big day yesterday", detail: `${int(round(yesterday.tss))} TSS`, points: -8 });
  }
  let streak = 0;
  for (let i = points.length - 2; i >= 0 && points[i]!.tss >= 20; i--) streak++;
  if (streak >= 5) factors.push({ title: "Days in a row", detail: `${streak} training days without a break`, points: -5 });
  let total = 0;
  for (const f of factors) total += f.points;
  const score = int(Math.min(Math.max(READINESS.baseline + total, 0), 100));
  const level: ReadinessLevel = score >= READINESS.readyFrom ? "ready" : score >= READINESS.steadyFrom ? "steady" : "recover";
  const out: Readiness = { score, level, factors, health: [...health] };
  if (feeling !== undefined) out.feeling = feeling;
  if (soreness !== undefined) out.soreness = soreness;
  return out;
}

/** Each marker as a factor, together capped above feeling awful. */
export function readinessHealthFactors(health: readonly HealthMarker[], feeling?: Feeling, soreness?: Soreness): ReadinessFactor[] {
  // Above-normal HRV is adaptation or overload; a raised resting HR or a poor check-in says which.
  const corroborated =
    health.some((m) => m.kind === "restingHeartRate" && m.status === "high") ||
    (feeling !== undefined && feeling <= FEELING.tired) ||
    (soreness !== undefined && soreness >= SORENESS.sore);
  let budget: number = READINESS.healthCap;
  return health.map((marker) => {
    const raw = readinessHealthFactor(marker, corroborated);
    const points = Math.max(raw.points, budget);
    budget -= points;
    return { title: raw.title, detail: raw.detail, points };
  });
}

/** Only the direction that signals strain counts; the other side of normal shows at zero. */
export function readinessHealthFactor(marker: HealthMarker, highHRVCounts = false): ReadinessFactor {
  let points = 0;
  if (marker.kind === "hrv") {
    points = marker.status === "low" || (marker.status === "high" && highHRVCounts) ? READINESS.lowHRV : 0;
  } else if (marker.kind === "restingHeartRate") {
    points = isStrain(marker) ? READINESS.raisedRestingHR : 0;
  } else {
    points = isStrain(marker) ? sleepPoints(marker) : 0;
  }
  return { title: HEALTH_MARKER_TITLES[marker.kind], detail: markerDetail(marker), points };
}

/** Six hours or less (or below the rider's normal) takes 5, under seven 2, each further short night in a row 1 more. */
function sleepPoints(marker: HealthMarker): number {
  const night = marker.status === "low" ? READINESS.shortSleep : READINESS.shortishSleep;
  const extra = Math.max(READINESS.shortNightInARow * Math.max((marker.shortNights ?? 1) - 1, 0), READINESS.shortNightsExtraCap);
  return night + extra;
}

/** "From your training load, how you feel and Health". */
export function readinessSource(r: Readiness): string {
  const parts = ["your training load"];
  if (r.feeling !== undefined || r.soreness !== undefined) parts.push("how you feel");
  if (r.health.length > 0) parts.push("Health");
  const joined = parts.length > 1 ? `${parts.slice(0, -1).join(", ")} and ${parts[parts.length - 1]}` : parts[0];
  return `From ${joined}`;
}

export const READINESS_HEADLINES: Record<ReadinessLevel, string> = {
  ready: "You're ready to train",
  steady: "Ready for steady work",
  recover: "Take it easy today",
};

export const READINESS_ADVICE: Record<ReadinessLevel, string> = {
  ready: "Your load is balanced. A good day for quality.",
  steady: "Some fatigue is showing. Ride as planned, but keep hard efforts controlled.",
  recover: "Fatigue is high. An easy spin or a day off will pay off more than intervals.",
};

function isFeeling(n: number | undefined): n is Feeling {
  return n !== undefined && Number.isInteger(n) && n >= 1 && n <= 5;
}

function isSoreness(n: number | undefined): n is Soreness {
  return n !== undefined && Number.isInteger(n) && n >= 1 && n <= 4;
}

export function feelingOn(ctx: EngineContext, profile: Pick<AthleteProfile, "checkIns">, date: Instant): Feeling | undefined {
  const v = profile.checkIns?.[ctx.cal.day(date)];
  return isFeeling(v) ? v : undefined;
}

export function sorenessOn(ctx: EngineContext, profile: Pick<AthleteProfile, "soreness">, date: Instant): Soreness | undefined {
  const v = profile.soreness?.[ctx.cal.day(date)];
  return isSoreness(v) ? v : undefined;
}

function keepTwoWeeks(ctx: EngineContext, all: Record<DayString, number>, date: Instant): Record<DayString, number> {
  const cutoff = ctx.cal.day(ctx.cal.addDays(date, -14));
  return Object.fromEntries(Object.entries(all).filter(([k]) => k >= cutoff));
}

/** Records the day's check-in and drops ones older than two weeks. */
export function checkIn<P extends Pick<AthleteProfile, "checkIns">>(ctx: EngineContext, profile: P, feeling: Feeling, date: Instant): P {
  const all = { ...(profile.checkIns ?? {}), [ctx.cal.day(date)]: feeling };
  return { ...profile, checkIns: keepTwoWeeks(ctx, all, date) };
}

/** Records the day's soreness answer and drops ones older than two weeks. */
export function recordSoreness<P extends Pick<AthleteProfile, "soreness">>(ctx: EngineContext, profile: P, answer: Soreness, date: Instant): P {
  const all = { ...(profile.soreness ?? {}), [ctx.cal.day(date)]: answer };
  return { ...profile, soreness: keepTwoWeeks(ctx, all, date) };
}
