// Lays out one week (spec/engine/week-planner.md), ported from WeekPlanner.swift: a long ride, the quality sessions
// kept apart, strength on easy days, endurance filling the rest.
import type { Instant } from "../core/calendar";
import type { EngineContext } from "../core/context";
import type {
  AthleteProfile,
  FitnessTest,
  PlannedSession,
  RideVariant,
  StrengthSessionTemplate,
  TrainingWeek,
  WorkoutCategory,
  WorkoutTemplate,
} from "../core/models";
import { isKeyCategory, isOnRamp } from "../core/models";
import { int, maxBy, sortedBy } from "../core/swift";
import { estimatedTSS, strengthMinutes } from "../library/strength";
import { durationMinutes, intensityFactor, tss } from "../library/workout";
import { activeBias, leaningOn, NO_BIAS } from "./bias";
import { rampCovers, rampIsEasy, rampScaled, rampShare, type ReturnRamp, returnRamp } from "./breaks";
import { durabilityTemplate } from "./durability";
import {
  cappedBias,
  KEPT_VO2MAX_NOTE,
  keptVO2maxSlot,
  longRideShare,
  narrowed,
  nudgedQualityMinutes,
  NudgedRotation,
  nudgedRotation,
  nudgedStrengthCount,
  nudgeIntensity,
} from "./nudges";
import {
  CYCLE_LENGTH,
  type CyclePosition,
  keyCategories,
  keySessionCount,
  ON_RAMP_CYCLES,
  strengthCount,
  type TrainingStatus,
} from "./periodization";
import { newSession, rideKind, strengthKind } from "./plan";
import { limiterOn } from "./profile";

export const EASING_NOTE = "Easing back in after your break";
/** Endurance riding averages about this much TSS an hour. */
export const ENDURANCE_TSS_PER_HOUR = 46;
/** Endurance rides carrying three sets of 3×30 s sprints, for the sprint focus. */
export const SPRINT_FAMILY = "end-sprints";
export const LESS_TRAINED_SPACING_PENALTY = 100;
export const SPRINT_RIDES_PER_WEEK = 2;

export interface WeekPlanOptions {
  /** Template ids of the weeks before, so a week doesn't repeat them. */
  avoiding?: Iterable<string>;
  test?: FitnessTest;
  status?: TrainingStatus;
  /** The rest of a week already under way: strength only on the days it allows, less what's already in the week. */
  strengthRest?: { allows: (day: number) => boolean; already: number };
}

export function planWeek(
  ctx: EngineContext,
  weekStart: Instant,
  position: CyclePosition,
  target: number,
  profile: AthleteProfile,
  options: WeekPlanOptions = {},
): TrainingWeek {
  const cal = ctx.cal;
  const status = options.status ?? "trained";
  const days = [0, 1, 2, 3, 4, 5, 6].map((d) => cal.addDays(weekStart, d));
  const rawRamp = returnRamp(ctx, profile);
  const ramp = rawRamp && rampCovers(ctx, rawRamp, weekStart) ? rawRamp : undefined;
  const targetTSS = ramp ? rampScaled(ctx, ramp, target, weekStart) : target;
  const test = ramp === undefined ? options.test : undefined;
  const minutes = days.map((d) => profile.availability[String(cal.weekday(d))] ?? 0);
  const rideDays = days.map((_, i) => i).filter((i) => minutes[i]! >= 30);
  const sessions: PlannedSession[] = [];
  const seed = position.cycle * 7 + position.weekInCycle;
  const used = new Set<string>();
  for (const id of options.avoiding ?? []) used.add(ctx.lib.template(id)?.family ?? id);
  const limiter = limiterOn(profile, weekStart);
  const notes: string[] = [];
  const bias = cappedBias(leaningOn(activeBias(profile.trainingBias ?? NO_BIAS, weekStart), limiter), status, notes);

  const add = (template: WorkoutTemplate, day: number, variant: RideVariant, note?: string, key?: boolean) => {
    sessions.push(
      newSession(ctx, {
        date: days[day]!,
        kind: rideKind(template.id, variant),
        plannedTSS: tss(template, variant),
        durationMinutes: durationMinutes(template, variant),
        isKey: key ?? isKeyCategory(template.category),
        note,
      }),
    );
    minutes[day]! -= durationMinutes(template, variant);
    used.add(template.family);
  };

  const longDay = maxBy(rideDays, (l, r) =>
    minutes[l] !== minutes[r] ? minutes[l]! < minutes[r]! : Math.abs(l - 5) > Math.abs(r - 5),
  );

  const keyCount = Math.min(
    keySessionCount(position.phase, profile.focus, position.cycle, rideDays.length),
    ramp === undefined ? 2 : 1,
  );
  const keyDays = chooseKeyDays(
    keyCount,
    rideDays.filter((d) => d !== longDay && minutes[d]! >= 45 && !(ramp && rampIsEasy(ctx, ramp, days[d]!))),
    longDay,
    minutes,
    status,
  );
  const baseRotation = keyCategories(profile.focus, position.phase);
  const rotation = new NudgedRotation(baseRotation, nudgedRotation(baseRotation, bias, position.phase, notes));
  const turn = ((position.cycle - 1) * CYCLE_LENGTH + position.weekInCycle - 1) * 2;
  const keptVO2max = keptVO2maxSlot(bias, position.cycle, profile.focus, (phase) =>
    Math.min(keySessionCount(phase, profile.focus, position.cycle, rideDays.length), ramp === undefined ? 2 : 1),
  );
  const sortedKeyDays = [...keyDays].sort((a, b) => a - b);
  sortedKeyDays.forEach((day, k) => {
    if (baseRotation.length === 0) return;
    const variant: RideVariant = profile.hasSmartTrainer && day < 5 ? "indoor" : "outdoor";
    const room = position.phase === "recovery" ? Math.min(minutes[day]!, 50) : minutes[day]!;
    const aim = nudgedQualityMinutes(qualityMinutes(profile.focus), bias);
    const desired = Math.min(room, position.phase === "recovery" ? 45 : aim);
    const testPick = k === 0 && test !== undefined && test !== "aerobicDurability" ? testTemplate(ctx, test, minutes[day]!) : undefined;
    if (testPick) {
      add(testPick, day, test === "ramp" ? "indoor" : variant, "Fitness test");
      return;
    }
    for (let step = 0; step < baseRotation.length; step++) {
      const keepsVO2max = step === 0 && keptVO2max !== undefined && keptVO2max.week === position.weekInCycle && keptVO2max.slot === k;
      if (keepsVO2max) notes.push(KEPT_VO2MAX_NOTE);
      const category: WorkoutCategory = keepsVO2max ? "vo2max" : rotation.category(seed + k + step, turn + k);
      const intensity = nudgeIntensity(category, bias, position.phase, notes);
      const template = pick(ctx, category, room, desired, variant, seed + k, used, intensity);
      if (template) {
        add(template, day, variant);
        if (intensity > 0) sessions[sessions.length - 1]!.nudgedHarder = true;
        break;
      }
    }
  });

  const rest = options.strengthRest;
  const strengthWanted = nudgedStrengthCount(strengthCount(position.phase, profile), bias, position.phase, profile, notes);
  sessions.push(
    ...placeStrength(
      ctx,
      Math.max(0, strengthWanted - (rest?.already ?? 0)),
      strengthTemplates(ctx, position, profile),
      days,
      keyDays,
      longDay,
      minutes,
      seed,
      rest?.allows ?? (() => true),
    ),
  );

  let remaining = targetTSS;
  {
    let planned = 0;
    for (const s of sessions) planned += s.plannedTSS;
    remaining = targetTSS - planned;
  }
  let sprintRides = profile.focus === "sprint" && position.phase !== "recovery" ? SPRINT_RIDES_PER_WEEK : 0;

  if (longDay !== undefined) {
    const share = longRideShare(position.phase === "recovery" ? 0.3 : 0.38, bias, position.phase, notes);
    const desired = Math.max(60, Math.min(minutes[longDay]!, int(((targetTSS * share) / ENDURANCE_TSS_PER_HOUR) * 60)));
    const template = longRide(ctx, position, profile, test, minutes[longDay]!, desired, seed, used, sprintRides > 0);
    if (template) {
      if (template.family === SPRINT_FAMILY) sprintRides -= 1;
      add(template, longDay, "outdoor", template.test === undefined ? "Long ride" : "Fitness test", false);
      remaining -= tss(template, "outdoor");
    }
  }

  const fillDays = rideDays.filter((d) => !keyDays.includes(d) && d !== longDay && minutes[d]! >= 30);
  let fillMinutes = 0;
  for (const d of fillDays) fillMinutes += minutes[d]!;
  for (const day of fillDays) {
    if (!(remaining > 15 && fillMinutes > 0)) continue;
    const share = (remaining * minutes[day]!) / fillMinutes;
    const desired = int((share / ENDURANCE_TSS_PER_HOUR) * 60);
    const beforeKey = keyDays.includes(day + 1);
    const category: WorkoutCategory = beforeKey || desired < 40 || position.phase === "recovery" ? "recovery" : "endurance";
    const variant: RideVariant = profile.hasSmartTrainer && desired < 60 && day < 5 ? "indoor" : "outdoor";
    const cap = beforeKey ? Math.min(minutes[day]!, 60) : minutes[day]!;
    const sprinted =
      category === "endurance" && sprintRides > 0
        ? pick(ctx, "endurance", cap, Math.max(30, desired), variant, seed + day, used, 0, (t) =>
            t.family === SPRINT_FAMILY && Math.abs(durationMinutes(t, variant) - desired) <= 30,
          )
        : undefined;
    if (sprinted) {
      add(sprinted, day, variant);
      sprintRides -= 1;
    } else {
      const template = pick(ctx, category, cap, Math.max(30, desired), variant, seed + day, used);
      if (template) add(template, day, variant);
    }
  }

  return finishWeek(ctx, sessions, weekStart, position, targetTSS, ramp, notes);
}

function chooseKeyDays(count: number, candidates: number[], longDay: number | undefined, minutes: number[], status: TrainingStatus) {
  const keyDays: number[] = [];
  for (let i = 0; i < count; i++) {
    const score = (day: number) => scoreDay(day, keyDays, longDay, minutes, status);
    const ranked = sortedBy(
      candidates.filter((d) => !keyDays.includes(d)),
      (a, b) => score(a) > score(b),
    );
    if (ranked.length === 0) break;
    keyDays.push(ranked[0]!);
  }
  return keyDays;
}

function scoreDay(day: number, keyDays: number[], longDay: number | undefined, minutes: number[], status: TrainingStatus) {
  let score = Math.min(minutes[day]!, 120);
  if (longDay !== undefined && Math.abs(longDay - day) === 1) score -= 150;
  if (keyDays.some((k) => Math.abs(k - day) <= 1)) score -= 300;
  if (status === "lessTrained" && keyDays.some((k) => Math.abs(k - day) === 2)) score -= LESS_TRAINED_SPACING_PENALTY;
  if (day === 1 || day === 3) score += 25;
  return score;
}

function finishWeek(
  ctx: EngineContext,
  input: PlannedSession[],
  start: Instant,
  position: CyclePosition,
  targetTSS: number,
  ramp: ReturnRamp | undefined,
  notes: string[],
): TrainingWeek {
  const sessions = input.map((s) => ({ ...s }));
  if (ramp) {
    for (const s of sessions) {
      if (s.note === undefined && rampShare(ctx, ramp, s.date) !== undefined) s.note = EASING_NOTE;
    }
  }
  const week: TrainingWeek = {
    start: ctx.cal.startOfDay(start),
    phase: position.phase,
    cycle: position.cycle,
    weekInCycle: position.weekInCycle,
    targetTSS,
    sessions: sortedBy(sessions, (a, b) => (a.date !== b.date ? a.date < b.date : a.isKey && !b.isKey)),
  };
  const unique = [...new Set(notes)];
  if (unique.length > 0) week.nudgeNotes = unique;
  return week;
}

function placeStrength(
  ctx: EngineContext,
  count: number,
  pool: StrengthSessionTemplate[],
  days: Instant[],
  keyDays: number[],
  longDay: number | undefined,
  minutes: number[],
  seed: number,
  allows: (day: number) => boolean,
): PlannedSession[] {
  const sessions: PlannedSession[] = [];
  const candidates = sortedBy(
    days
      .map((_, i) => i)
      .filter((d) => allows(d) && !keyDays.includes(d) && !keyDays.includes(d + 1) && d !== longDay && minutes[d]! >= 40),
    (a, b) => minutes[a]! > minutes[b]!,
  );
  const strengthDays: number[] = [];
  for (const day of candidates) {
    if (!(strengthDays.length < count)) continue;
    if (strengthDays.some((d) => Math.abs(d - day) < 2)) continue;
    strengthDays.push(day);
  }
  const afterRide = new Set<number>();
  if (strengthDays.length < count) {
    const fallback = keyDays.find((d) => allows(d) && minutes[d]! >= 40 && !keyDays.includes(d + 1) && !strengthDays.includes(d));
    if (fallback !== undefined) {
      strengthDays.push(fallback);
      afterRide.add(fallback);
    }
  }
  [...strengthDays].sort((a, b) => a - b).forEach((day, k) => {
    if (pool.length === 0) return;
    const template = pool[(seed + k) % pool.length]!;
    const length = strengthMinutes(template);
    sessions.push(
      newSession(ctx, {
        date: days[day]!,
        kind: strengthKind(template.id),
        plannedTSS: estimatedTSS(template),
        durationMinutes: length,
        isKey: false,
        note: afterRide.has(day) ? "After your ride, at least 3 hours apart" : undefined,
      }),
    );
    minutes[day]! -= length;
  });
  return sessions;
}

/** How long a quality session aims to be: longer for sustained-effort focuses, shorter on the on-ramps. */
export function qualityMinutes(focus: AthleteProfile["focus"]): number {
  switch (focus) {
    case "gettingStarted":
      return 60;
    case "comeback":
      return 70;
    case "climbing":
    case "endurance":
      return 95;
    default:
      return 80;
  }
}

export function strengthTemplates(ctx: EngineContext, position: CyclePosition, profile: AthleteProfile): StrengthSessionTemplate[] {
  const novice = ctx.lib.noviceSessions;
  if (isOnRamp(profile.focus) && position.cycle <= ON_RAMP_CYCLES && position.phase !== "recovery" && novice.length > 0) {
    return novice;
  }
  switch (position.phase) {
    case "base": {
      const foundation = ctx.lib.strengthSessionsFor("foundation");
      if (profile.focus === "sprint") return foundation;
      if (isOnRamp(profile.focus)) return foundation.filter((s) => s.id !== "str-power");
      return foundation.filter((s) => s.id !== "str-power" || position.cycle % 2 === 0);
    }
    case "build":
      return ctx.lib.strengthSessionsFor("maintenance");
    case "recovery":
      return ctx.lib.strengthSessionsFor("mobility");
  }
}

/** The week's long ride: steady in recovery, efforts in the late build week, a durability test when due, else endurance. */
export function longRide(
  ctx: EngineContext,
  position: CyclePosition,
  profile: AthleteProfile,
  test: FitnessTest | undefined,
  max: number,
  desired: number,
  seed: number,
  avoid: Set<string>,
  sprints = false,
): WorkoutTemplate | undefined {
  if (test === "aerobicDurability") {
    const template = durabilityTemplate(ctx, profile, max);
    if (template) return template;
  }
  if (position.phase === "recovery") {
    return pick(ctx, "endurance", max, desired, "outdoor", seed, avoid, 0, (t) => intensityFactor(t) <= 0.7);
  }
  if (position.phase === "build" && position.weekInCycle === 3) {
    const categories = [...new Set<WorkoutCategory>([...keyCategories(profile.focus, "build"), "tempo"])].sort((a, b) =>
      a < b ? -1 : a > b ? 1 : 0,
    );
    const efforts = categories
      .map((c) => pick(ctx, c, max, desired, "outdoor", seed, avoid, 0, (t) => t.isLongRide))
      .filter((t): t is WorkoutTemplate => t !== undefined)
      .filter((t) => durationMinutes(t) >= Math.min(desired, 120));
    if (efforts.length > 0) return efforts[Math.abs(seed) % efforts.length];
  }
  if (sprints) {
    const template = pick(
      ctx,
      "endurance",
      max,
      desired,
      "outdoor",
      seed,
      avoid,
      0,
      (t) => t.family === SPRINT_FAMILY && Math.abs(durationMinutes(t) - desired) <= 30,
    );
    if (template) return template;
  }
  const category: WorkoutCategory = profile.focus === "endurance" && position.phase === "build" ? "tempo" : "endurance";
  return (
    pick(ctx, "endurance", max, desired, "outdoor", seed, avoid) ?? pick(ctx, category, max, desired, "outdoor", seed, avoid)
  );
}

export function testTemplate(ctx: EngineContext, test: FitnessTest, max: number): WorkoutTemplate | undefined {
  return ctx.lib.templates("test").find((t) => t.test === test && durationMinutes(t) <= max);
}

const defaultMatching = (t: WorkoutTemplate) => t.test === undefined && !t.isLongRide && t.family !== SPRINT_FAMILY;

/**
 * One length per workout, the one closest to `desired` that fits `max`; rotates among every workout about as close,
 * skipping recent ones. Tests and long-ride workouts only come in through `matching`.
 */
export function pick(
  ctx: EngineContext,
  category: WorkoutCategory,
  max: number,
  desired: number,
  variant: RideVariant,
  seed: number,
  avoid: ReadonlySet<string>,
  intensity = 0,
  matching: (t: WorkoutTemplate) => boolean = defaultMatching,
): WorkoutTemplate | undefined {
  const distance = (t: WorkoutTemplate) => Math.abs(durationMinutes(t, variant) - desired);
  const fitting = ctx.lib.templates(category).filter((t) => durationMinutes(t, variant) <= max && matching(t));
  const groups = new Map<string, WorkoutTemplate[]>();
  for (const t of fitting) {
    const list = groups.get(t.family) ?? [];
    list.push(t);
    groups.set(t.family, list);
  }
  const best: WorkoutTemplate[] = [];
  for (const list of groups.values()) {
    let m = list[0]!;
    for (const t of list) if (distance(t) < distance(m)) m = t;
    best.push(m);
  }
  const ranked = sortedBy(best, (a, b) => (distance(a) !== distance(b) ? distance(a) < distance(b) : a.id < b.id));
  const closest = ranked[0];
  if (!closest) return undefined;
  const near = narrowed(
    ranked.filter((t) => distance(t) <= distance(closest) + 10),
    intensity,
    variant,
  );
  const fresh = near.filter((t) => !avoid.has(t.family));
  const pool = fresh.length === 0 ? near : fresh;
  return pool[Math.abs(seed * 7919) % pool.length];
}
