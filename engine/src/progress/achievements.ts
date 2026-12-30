// What earns each achievement, read from activities and the plan alone (Achievement.swift, AchievementRules.swift).
// None rewards riding more days in a row or harder than planned.
import { addSeconds, type Instant } from "../core/calendar";
import type { EngineContext } from "../core/context";
import { type Activity, isRideSport, type PlannedSession, type TrainingPlan, type WorkoutTemplate } from "../core/models";
import type { World } from "../events/world";
import { complianceScore } from "../library/compliance";
import { estimateCriticalPower } from "../metrics/criticalPower";
import { isRealFTPChange, testFTPFromCurve } from "../metrics/fitnessTest";
import { mergeCurves } from "../metrics/powerCurve";
import { CYCLE_LENGTH } from "../planning/periodization";
import { verdict } from "../planning/replanner";
import { officialEventResult } from "../ride/judge";
import { bestStreak, type StreakDay, streakMilestones } from "./streak";
import { activityCompliance } from "./xp";

export type AchievementGroup = "training" | "consistency" | "challenges" | "events";

export const ACHIEVEMENT_GROUP_TITLES: Record<AchievementGroup, string> = {
  training: "Training",
  consistency: "Consistency",
  challenges: "Challenges",
  events: "Events",
};

export interface Achievement {
  id: string;
  title: string;
  /** How it's earned, as the rider reads it. */
  detail: string;
  symbol: string;
  group: AchievementGroup;
  /** Each time it was earned, oldest first; empty until it is. */
  earned: Instant[];
  /** Toward the next time, 0–1, with a label ("3 of 5"); absent when there's nothing to count. */
  progress?: number;
  progressLabel?: string;
}

/** A route's badge: earned by riding a whole lap of it in Zephyr Ride. */
export interface RouteBadge {
  id: string;
  name: string;
  isClassicClimb: boolean;
  completions: Instant[];
}

export const STREAK_LENGTHS = [7, 14, 30, 60, 100];
export const BLOCK_SHARE = 0.8;
export const VO2_COMPLIANCE = 0.95;
export const EASY_LOAD_SHARE = 1.2;
export const EASY_RIDES = 5;
export const EVEREST_M = 8848.0;
export const REGULAR_EVENTS = 10;

const ms = Date.parse;
const byTime = (a: Instant, b: Instant): number => ms(a) - ms(b);
const latest = (dates: readonly Instant[]): Instant => dates.reduce((a, b) => (ms(b) > ms(a) ? b : a));
const earliest = (dates: readonly Instant[]): Instant | undefined =>
  dates.length === 0 ? undefined : dates.reduce((a, b) => (ms(b) < ms(a) ? b : a));

function achievement(a: Omit<Achievement, "earned"> & { earned: Instant[] }): Achievement {
  const out: Achievement = { ...a, earned: [...a.earned].sort(byTime) };
  if (out.progress === undefined) delete out.progress;
  if (out.progressLabel === undefined) delete out.progressLabel;
  return out;
}

/** `Int.formatted()` in the apps' en locale: thousands grouped with commas. */
export function groupedInt(n: number): string {
  const digits = String(Math.abs(Math.trunc(n))).replace(/\B(?=(\d{3})+(?!\d))/g, ",");
  return n < 0 ? `-${digits}` : digits;
}

export interface AchievementContext {
  activities: readonly Activity[];
  plan: TrainingPlan;
  session: (a: Activity) => PlannedSession | undefined;
  streakDays: readonly StreakDay[];
  now: Instant;
}

export function evaluateAchievements(
  ctx: EngineContext,
  c: AchievementContext,
  world: World,
  routeBadges: readonly RouteBadge[],
): Achievement[] {
  return [...training(ctx, c), ...consistency(ctx, c), ...challenges(c, world, routeBadges), ...events(c)];
}

// Events: races finished and placed, points jerseys, and events ridden; the result, not the effort, earns them.

interface ResultFacts {
  kind: string;
  place?: number;
  categoryPlace?: number;
  jerseys?: string[];
}

function events(c: AchievementContext): Achievement[] {
  // Only results the server stands behind: a device's own is provisional (engine/src/ride/judge.ts).
  const result = (a: Activity): ResultFacts => officialEventResult(a) as unknown as ResultFacts;
  const ridden = c.activities.filter((a) => officialEventResult(a) !== undefined).sort((a, b) => byTime(a.startDate, b.startDate));
  const races = ridden.filter((a) => result(a).kind === "race" && result(a).place !== undefined);
  const dates = (include: (r: ResultFacts) => boolean) => races.filter((a) => include(result(a))).map((a) => a.startDate);
  const best = (r: ResultFacts) => (r.place === undefined ? undefined : Math.min(r.place, r.categoryPlace ?? r.place));
  const regular = ridden.length >= REGULAR_EVENTS ? [ridden[REGULAR_EVENTS - 1]!.startDate] : [];
  return [
    achievement({ id: "first-race", title: "First race", detail: "Finish a race in Zephyr Ride.", symbol: "flag.2.crossed.fill",
      group: "events", earned: races.length > 0 ? [races[0]!.startDate] : [] }),
    achievement({ id: "podium", title: "On the podium", detail: "Finish a race in the top three, overall or in your category.",
      symbol: "medal.fill", group: "events", earned: dates((r) => (best(r) ?? Number.MAX_SAFE_INTEGER) <= 3) }),
    achievement({ id: "race-win", title: "Race winner", detail: "Win a race, overall or your category.", symbol: "trophy.fill",
      group: "events", earned: dates((r) => best(r) === 1) }),
    achievement({ id: "points-jersey", title: "Points jersey",
      detail: "Finish a race with the most sprint or KOM points in the field.", symbol: "tshirt.fill", group: "events",
      earned: dates((r) => (r.jerseys ?? []).length > 0) }),
    achievement({ id: "regular", title: "Regular", detail: `Ride ${REGULAR_EVENTS} events: races, group rides or group workouts.`,
      symbol: "person.3.fill", group: "events", earned: regular,
      progress: Math.min(1, ridden.length / REGULAR_EVENTS),
      progressLabel: `${Math.min(ridden.length, REGULAR_EVENTS)} of ${REGULAR_EVENTS}` }),
  ];
}

// Training

function template(ctx: EngineContext, session: PlannedSession): WorkoutTemplate | undefined {
  return "ride" in session.kind ? ctx.lib.template(session.kind.ride.templateID) : undefined;
}

function training(ctx: EngineContext, c: AchievementContext): Achievement[] {
  const matched: { activity: Activity; session: PlannedSession }[] = [];
  for (const activity of c.activities) {
    const session = c.session(activity);
    if (session) matched.push({ activity, session });
  }
  const firstSession = earliest(matched.map((p) => p.activity.startDate));
  const vo2 = earliest(
    matched
      .filter((p) => {
        const compliance = activityCompliance(p.activity);
        const score = (compliance && complianceScore(compliance)) ?? 0;
        return template(ctx, p.session)?.category === "vo2max" && score >= VO2_COMPLIANCE;
      })
      .map((p) => p.activity.startDate),
  );
  const easy = matched
    .filter((p) => {
      if (template(ctx, p.session)?.category !== "recovery" || !(p.session.plannedTSS > 0)) return false;
      return (p.activity.sessionTSS ?? p.activity.tss ?? 0) / p.session.plannedTSS <= EASY_LOAD_SHARE;
    })
    .map((p) => p.activity.startDate)
    .sort(byTime);
  return [
    achievement({ id: "first-session", title: "First session", detail: "Complete your first planned session.",
      symbol: "flag.checkered", group: "training", earned: firstSession ? [firstSession] : [] }),
    achievement({ id: "easy-means-easy", title: "Easy means easy",
      detail: `Ride ${EASY_RIDES} recovery sessions no harder than planned.`, symbol: "leaf.fill", group: "training",
      earned: easy.length >= EASY_RIDES ? [easy[EASY_RIDES - 1]!] : [],
      progress: Math.min(1, easy.length / EASY_RIDES), progressLabel: `${Math.min(easy.length, EASY_RIDES)} of ${EASY_RIDES}` }),
    achievement({ id: "vo2-nailed", title: "VO2max, nailed", detail: "Ride a VO2max session with 95% or better interval compliance.",
      symbol: "lungs.fill", group: "training", earned: vo2 ? [vo2] : [] }),
    achievement({ id: "ftp-up", title: "FTP up",
      detail: "Raise your FTP with a fitness test, planned or from the Library, beyond test-to-test noise.",
      symbol: "chart.line.uptrend.xyaxis", group: "training", earned: ftpRises(ctx, c.activities, c.session) }),
  ];
}

/** Tests whose FTP rose past the estimate from the 90 days of riding before them by more than test noise. */
export function ftpRises(
  ctx: EngineContext,
  all: readonly Activity[],
  session: (a: Activity) => PlannedSession | undefined,
): Instant[] {
  const out: Instant[] = [];
  for (const activity of all) {
    const planned = session(activity);
    const ridden =
      (planned && template(ctx, planned)) ?? (activity.workoutID !== undefined ? ctx.lib.template(activity.workoutID) : undefined);
    const test = ridden?.test;
    const curve = activity.meanMax;
    if (test === undefined || curve === undefined) continue;
    const ftp = testFTPFromCurve(test, curve);
    if (ftp === undefined) continue;
    const start = ms(activity.startDate);
    const since = start - 90 * 86_400_000;
    const before = mergeCurves(
      all.filter((a) => ms(a.startDate) >= since && ms(a.startDate) < start && a.meanMax).map((a) => a.meanMax!),
    );
    const previous = estimateCriticalPower(before).eFTP;
    if (ftp > previous && isRealFTPChange(ftp, previous)) out.push(activity.startDate);
  }
  return out;
}

// Consistency

function consistency(ctx: EngineContext, c: AchievementContext): Achievement[] {
  return [perfectWeeks(ctx, c), blocks(ctx, c), streak(ctx, c)];
}

/** One badge with tiers: earned once for each length a run of kept days first reached. */
function streak(ctx: EngineContext, c: AchievementContext): Achievement {
  const best = bestStreak(ctx, c.streakDays);
  const reached: Instant[] = [];
  for (const length of STREAK_LENGTHS) {
    const first = streakMilestones(ctx, c.streakDays, length)[0];
    if (first !== undefined) reached.push(first);
  }
  const tier = reached.length > 0 ? STREAK_LENGTHS[Math.min(reached.length, STREAK_LENGTHS.length) - 1] : undefined;
  const next = STREAK_LENGTHS.find((l) => l > best);
  return achievement({
    id: "streak",
    title: `${tier ?? STREAK_LENGTHS[0]} days on plan`,
    detail:
      "Keep the plan days in a row: every session done, every rest day rested. Tiers at " +
      STREAK_LENGTHS.map(String).join(", ") +
      " days.",
    symbol: "calendar.badge.checkmark",
    group: "consistency",
    earned: reached,
    progress: next === undefined ? undefined : Math.min(1, best / next),
    progressLabel: next === undefined ? undefined : `Best ${best}, next tier ${next}`,
  });
}

/** Weeks over with every session done and no ride far harder than planned. */
function perfectWeeks(ctx: EngineContext, c: AchievementContext): Achievement {
  const today = ms(ctx.cal.startOfDay(c.now));
  const byID = new Map<string, Activity>();
  for (const a of c.activities) if (!byID.has(a.id)) byID.set(a.id, a);
  const weeks = c.plan.weeks.filter((week) => {
    if (ms(ctx.cal.addDays(week.start, 7)) > today) return false;
    const sessions = week.sessions.filter((s) => s.status !== "skipped");
    return (
      sessions.length > 0 &&
      sessions.every((session) => {
        if (session.status !== "completed") return false;
        const activity = session.activityID === undefined ? undefined : byID.get(session.activityID);
        if (!("ride" in session.kind) || !activity) return true;
        return verdict(activity, session) !== "overdone";
      })
    );
  });
  return achievement({ id: "perfect-week", title: "Perfect week",
    detail: "Finish a week with every planned session done, none ridden far harder than planned.",
    symbol: "checkmark.seal.fill", group: "consistency", earned: weeks.map((w) => ctx.cal.addDays(w.start, 6)) });
}

/** Four-week blocks over with at least 80% of their sessions done. */
function blocks(ctx: EngineContext, c: AchievementContext): Achievement {
  const today = ms(ctx.cal.startOfDay(c.now));
  const cycles = new Map<number, typeof c.plan.weeks>();
  for (const week of c.plan.weeks) cycles.set(week.cycle, [...(cycles.get(week.cycle) ?? []), week]);
  const done: Instant[] = [];
  for (const weeks of cycles.values()) {
    const sorted = [...weeks].sort((a, b) => byTime(a.start, b.start));
    const last = sorted[sorted.length - 1];
    if (sorted.length !== CYCLE_LENGTH || sorted[0]?.weekInCycle !== 1 || !last) continue;
    if (ms(ctx.cal.addDays(last.start, 7)) > today) continue;
    const sessions = sorted.flatMap((w) => w.sessions).filter((s) => s.status !== "skipped");
    const completed = sessions.filter((s) => s.status === "completed").length;
    if (sessions.length === 0 || completed / sessions.length < BLOCK_SHARE) continue;
    done.push(ctx.cal.addDays(last.start, 6));
  }
  return achievement({ id: "block-complete", title: "Block complete",
    detail: "Finish a four-week training block with at least 80% of its sessions done.",
    symbol: "square.stack.3d.up.fill", group: "consistency", earned: done });
}

// Challenges

interface EffortFacts {
  segmentID: string;
  startSec: number;
}

function challenges(c: AchievementContext, world: World, routeBadges: readonly RouteBadge[]): Achievement[] {
  const rides = c.activities.filter((a) => isRideSport(a.sport)).sort((a, b) => byTime(a.startDate, b.startDate));
  const everest: Instant[] = [];
  let climbed = 0;
  for (const ride of rides) {
    climbed += ride.elevationM ?? 0;
    while (climbed >= EVEREST_M * (everest.length + 1)) everest.push(ride.startDate);
  }
  const toward = climbed - EVEREST_M * everest.length;
  const result: Achievement[] = [
    achievement({ id: "everest", title: "Everest", detail: "Climb 8,848 m, the height of Everest, over all your rides.",
      symbol: "mountain.2.fill", group: "challenges", earned: everest, progress: toward / EVEREST_M,
      progressLabel: `${groupedInt(Math.trunc(toward))} of ${groupedInt(EVEREST_M)} m` }),
  ];
  const firstEffort = new Map<string, Instant>();
  for (const ride of rides) {
    for (const effort of (ride.segmentEfforts ?? []) as EffortFacts[]) {
      if (!firstEffort.has(effort.segmentID)) firstEffort.set(effort.segmentID, addSeconds(ride.startDate, effort.startSec));
    }
  }
  for (const climb of world.climbs) {
    const first = firstEffort.get(climb.segmentID);
    result.push(achievement({ id: `summit-${climb.segmentID}`, title: climb.name,
      detail: `Ride ${climb.name} from its foot to the summit.`, symbol: "flag.fill", group: "challenges",
      earned: first ? [first] : [] }));
  }
  const ridden = world.segmentIDs.flatMap((id) => (firstEffort.has(id) ? [firstEffort.get(id)!] : []));
  const allSegments = ridden.length === world.segmentIDs.length && ridden.length > 0;
  result.push(achievement({ id: "segment-hunter", title: "Segment hunter",
    detail: "Set a personal record on every segment of Aeolia and its climbs.", symbol: "stopwatch.fill", group: "challenges",
    earned: allSegments ? [latest(ridden)] : [],
    progress: world.segmentIDs.length === 0 ? undefined : ridden.length / world.segmentIDs.length,
    progressLabel: `${ridden.length} of ${world.segmentIDs.length}` }));
  const loops = routeBadges.filter((b) => !b.isClassicClimb);
  const firsts = loops.flatMap((b) => b.completions.slice(0, 1));
  result.push(achievement({ id: "all-of-aeolia", title: "All of Aeolia", detail: "Earn the badge of every route round the island.",
    symbol: "map.fill", group: "challenges",
    earned: firsts.length === loops.length && loops.length > 0 ? [latest(firsts)] : [],
    progress: loops.length === 0 ? undefined : firsts.length / loops.length,
    progressLabel: `${firsts.length} of ${loops.length}` }));
  return result;
}

export const isEarned = (a: Achievement): boolean => a.earned.length > 0;
