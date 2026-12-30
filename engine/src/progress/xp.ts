// XP for time trained and a bonus for riding the plan as planned (XP.swift, spec/engine/progression.md).
import type { EngineContext } from "../core/context";
import { type Activity, isRideSport, type PlannedSession } from "../core/models";
import { round } from "../core/swift";
import { complianceScore, inBand, LOAD_BAND, type WorkoutCompliance } from "../library/compliance";
import { officialEventResult } from "../ride/judge";

export type XPBonus = "none" | "onPlan" | "nailed";

export const XP_BONUS_TITLES: Record<XPBonus, string> = { none: "Time trained", onPlan: "On plan", nailed: "Nailed it" };

export interface XPAward {
  activityID: string;
  date: string;
  base: number;
  bonus: XPBonus;
  bonusXP: number;
  /** A Zephyr Ride event finished with a result the server stands behind, when it didn't override the plan. */
  eventXP: number;
}

export const XP_PER_MINUTE = 10;
export const XP_DAILY_MINUTES_CAP = 300;
export const XP_ON_PLAN_BONUS = 0.5;
export const XP_NAILED_BONUS = 1.0;
export const XP_ON_PLAN_COMPLIANCE = 0.85;
export const XP_NAILED_COMPLIANCE = 0.95;
export const XP_EVENT_BONUS = 0.25;

export const awardTotal = (a: XPAward): number => a.base + a.bonusXP + a.eventXP;

/** The compliance the server judged the ride with (engine/src/ride/judge.ts); a device's own never reaches it. */
export const activityCompliance = (a: Activity): WorkoutCompliance | undefined => a.compliance as WorkoutCompliance | undefined;

/** Every activity's award, oldest first. `session` finds the planned session an activity completed. */
export function xpAwards(
  ctx: EngineContext,
  activities: readonly Activity[],
  session: (a: Activity) => PlannedSession | undefined,
): XPAward[] {
  const minutesByDay = new Map<string, number>();
  const sorted = [...activities].sort((a, b) => Date.parse(a.startDate) - Date.parse(b.startDate));
  const awards: XPAward[] = [];
  for (const activity of sorted) {
    if (!isRideSport(activity.sport) && activity.sport !== "strength") continue;
    const day = ctx.cal.day(activity.startDate);
    const minutes = Math.trunc((activity.movingSec ?? activity.durationSec) / 60);
    const sofar = minutesByDay.get(day) ?? 0;
    const counted = Math.max(0, Math.min(minutes, XP_DAILY_MINUTES_CAP - sofar));
    minutesByDay.set(day, sofar + minutes);
    const base = counted * XP_PER_MINUTE;
    const planned = session(activity);
    const bonus = xpBonus(activity, planned);
    const share = bonus === "none" ? 0 : bonus === "onPlan" ? XP_ON_PLAN_BONUS : XP_NAILED_BONUS;
    const event = officialEventResult(activity) !== undefined && (planned === undefined || bonus !== "none");
    awards.push({
      activityID: activity.id,
      date: activity.startDate,
      base,
      bonus,
      bonusXP: round(base * share),
      eventXP: event ? round(base * XP_EVENT_BONUS) : 0,
    });
  }
  return awards;
}

/** Strength by being done; a ride within 80–120% of its planned load and, ridden in Zephyr, its intervals on target. */
export function xpBonus(activity: Activity, session: PlannedSession | undefined): XPBonus {
  if (!session || session.status !== "completed") return "none";
  if ("strength" in session.kind) return activity.sport === "strength" ? "onPlan" : "none";
  if (!isRideSport(activity.sport) || !(session.plannedTSS > 0)) return "none";
  const tss = activity.sessionTSS ?? activity.tss ?? 0;
  if (!inBand(LOAD_BAND, tss / session.plannedTSS)) return "none";
  const compliance = activityCompliance(activity);
  const score = compliance && complianceScore(compliance);
  if (score === undefined) return "onPlan";
  if (score >= XP_NAILED_COMPLIANCE) return "nailed";
  return score >= XP_ON_PLAN_COMPLIANCE ? "onPlan" : "none";
}
