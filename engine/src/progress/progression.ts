// The rider's XP, level, achievements, route badges and plan streak, derived from activities and the plan alone, so
// nothing of it is stored (Progression.swift, spec/engine/progression.md).
import type { Instant } from "../core/calendar";
import type { EngineContext } from "../core/context";
import type { Activity, PlannedSession, TrainingPlan } from "../core/models";
import { aeolia, type World } from "../events/world";
import { type Achievement, evaluateAchievements, type RouteBadge } from "./achievements";
import { garageItemSymbol, garageItemTitle, garageUnlocked } from "./garage";
import { type Level, levelFor, levelThreshold } from "./level";
import { bestStreak, currentStreak, streakDays } from "./streak";
import { awardTotal, type XPAward, type XPBonus, xpAwards, XP_PER_MINUTE } from "./xp";

export interface Progression {
  awards: XPAward[];
  level: Level;
  achievements: Achievement[];
  routeBadges: RouteBadge[];
  /** Planned days kept in a row up to today, and the longest run. */
  streak: number;
  bestStreak: number;
}

export interface EarnedItem {
  title: string;
  symbol: string;
}

/** A ride's progress, for its summary and the phone. */
export interface ProgressMoment {
  xp: number;
  bonus: XPBonus;
  bonusXP: number;
  level: Level;
  previousLevel: number;
  unlocks: EarnedItem[];
  routeBadges: EarnedItem[];
  achievements: EarnedItem[];
  /** Drops the ride earned and frame stages it reached, added by the server beside the progression (equipment.ts). */
  drops?: number;
  stages?: EarnedItem[];
}

/** A ride completes a route's badge when it covered at least a full lap of it. */
export const ROUTE_COMPLETION_SHARE = 0.99;

export const EMPTY_PROGRESSION: Progression = {
  awards: [],
  level: levelFor(0),
  achievements: [],
  routeBadges: [],
  streak: 0,
  bestStreak: 0,
};

const ms = Date.parse;

export function computeProgression(
  ctx: EngineContext,
  activities: readonly Activity[],
  plan: TrainingPlan,
  now: Instant,
  world: World = aeolia,
): Progression {
  const past = activities.filter((a) => ms(a.startDate) <= ms(now));
  const sessions = new Map<string, PlannedSession>();
  for (const week of plan.weeks) for (const s of week.sessions) if (s.activityID !== undefined) sessions.set(s.activityID, s);
  const session = (a: Activity) => sessions.get(a.id);
  const awards = xpAwards(ctx, past, session);
  const routeBadges: RouteBadge[] = world.routes.map((route) => ({
    id: route.id,
    name: route.name,
    isClassicClimb: route.isClassicClimb,
    completions: past
      .filter((a) => a.routeID === route.id && (a.distanceM ?? 0) >= route.lengthM * ROUTE_COMPLETION_SHARE)
      .map((a) => a.startDate)
      .sort((a, b) => ms(a) - ms(b)),
  }));
  const days = streakDays(ctx, plan, past, now);
  const context = { activities: past, plan, session, streakDays: days, now };
  return {
    awards,
    level: levelFor(awards.reduce((total, a) => total + awardTotal(a), 0)),
    achievements: evaluateAchievements(ctx, context, world, routeBadges),
    routeBadges,
    streak: currentStreak(ctx, days),
    bestStreak: bestStreak(ctx, days),
  };
}

export const progressionAward = (p: Progression, activityID: string): XPAward | undefined =>
  p.awards.find((a) => a.activityID === activityID);

export const progressionBadge = (p: Progression, routeID: string): RouteBadge | undefined =>
  p.routeBadges.find((b) => b.id === routeID);

/** The same rider this many minutes of riding short of the next level, to see a level-up live in development. */
export function minutesShortOfNextLevel(p: Progression, minutes: number): Progression {
  const next = levelThreshold(p.level.number + 1);
  return { ...p, level: levelFor(Math.max(p.level.startXP, next - minutes * XP_PER_MINUTE)) };
}

/** What changed since `earlier`: the new activity's XP, a level-up and its unlocks, and any badges. */
export function progressMoment(p: Progression, earlier: Progression, activityID: string): ProgressMoment {
  const award = progressionAward(p, activityID);
  const unlocks = garageUnlocked(earlier.level.number, p.level.number).map((item) => ({
    title: garageItemTitle(item),
    symbol: garageItemSymbol(item),
  }));
  const badges = p.routeBadges
    .filter((badge) => {
      const before = progressionBadge(earlier, badge.id);
      return badge.completions.length > (before?.completions.length ?? 0) && !(before && before.completions.length > 0);
    })
    .map((b) => ({ title: b.name, symbol: b.isClassicClimb ? "flag.fill" : "checkmark.seal.fill" }));
  const before = new Map<string, number>();
  for (const a of earlier.achievements) if (!before.has(a.id)) before.set(a.id, a.earned.length);
  const achievements = p.achievements
    .filter((a) => a.earned.length > (before.get(a.id) ?? 0))
    .map((a) => ({ title: a.earned.length > 1 ? `${a.title} ×${a.earned.length}` : a.title, symbol: a.symbol }));
  return {
    xp: award ? awardTotal(award) : 0,
    bonus: award?.bonus ?? "none",
    bonusXP: award?.bonusXP ?? 0,
    level: p.level,
    previousLevel: earlier.level.number,
    unlocks,
    routeBadges: badges,
    achievements,
  };
}

export const leveledUp = (m: ProgressMoment): boolean => m.level.number > m.previousLevel;
export const isNotableMoment = (m: ProgressMoment): boolean =>
  leveledUp(m) || m.routeBadges.length > 0 || m.achievements.length > 0;
