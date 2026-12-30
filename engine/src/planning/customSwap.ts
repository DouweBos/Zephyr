// Swapping a planned session for one of the rider's own workouts (CustomSwap.swift, spec/engine/custom-workouts.md):
// what changes in load and zones, and which of the planner's own rules the swap would break.
import type { EngineContext } from "../core/context";
import type { AthleteProfile, PlannedSession, RideVariant, TrainingPlan, TrainingWeek, WorkoutTemplate } from "../core/models";
import { isKeyCategory } from "../core/models";
import { templateZoneSeconds } from "../library/preview";
import { durationMinutes, intensityFactor, tss } from "../library/workout";
import { POWER_ZONES } from "../metrics/zones";
import { revertSwap } from "../weather/swaps";
import { clone, isRideKind, isStrengthKind, rideKind, templateIdOf, variantOf, WEEKDAY_TITLES, weekPlannedTSS } from "./plan";
import { OVERDONE_SHARE, sessionName } from "./replanner";

export interface SwapSide {
  name: string;
  tss: number;
  minutes: number;
  isKey: boolean;
  /** Seconds in each power zone, Z1 to Z7; all zero for strength. */
  zoneSeconds: number[];
}

export type SwapWarning =
  | { kind: "hardDaysBackToBack"; neighbour: string; before: boolean }
  | { kind: "strengthDayBefore" }
  | { kind: "recoveryWeek" }
  | { kind: "longerThanDay"; minutes: number; weekday: number }
  | { kind: "tomorrowEases" };

export interface CustomSwapPreview {
  planned: SwapSide;
  replacement: SwapSide;
  weekTSSBefore: number;
  weekTSSAfter: number;
  weekTarget: number;
  warnings: SwapWarning[];
}

/** The longest quality session a recovery week holds (the week planner's recovery-week cap). */
export const RECOVERY_WEEK_MINUTES = 50;

export function swapWarningMessage(warning: SwapWarning): string {
  switch (warning.kind) {
    case "hardDaysBackToBack":
      return `${warning.neighbour} is the day ${warning.before ? "before" : "after"}: the plan never puts two hard days back to back.`;
    case "strengthDayBefore":
      return "Strength is the day before: its fatigue carries into a hard session.";
    case "recoveryWeek":
      return `This is a recovery week: it keeps one short quality session (up to ${RECOVERY_WEEK_MINUTES} min) so the work sinks in.`;
    case "longerThanDay":
      return `Longer than the ${warning.minutes} min you have on ${WEEKDAY_TITLES[warning.weekday - 1]}s.`;
    case "tomorrowEases":
      return "Much harder than planned: tomorrow's ride will ease after it, as after any hard ride.";
  }
}

export const tssDelta = (p: CustomSwapPreview): number => p.replacement.tss - p.planned.tss;
export const minutesDelta = (p: CustomSwapPreview): number => p.replacement.minutes - p.planned.minutes;
export const zoneDeltaSeconds = (p: CustomSwapPreview): number[] =>
  p.replacement.zoneSeconds.map((s, i) => s - (p.planned.zoneSeconds[i] ?? 0));

/** The variant the custom workout rides in: a ride keeps its own, strength goes indoors when there's a trainer. */
function swapVariant(session: PlannedSession, profile: AthleteProfile): RideVariant {
  return variantOf(session.kind) ?? (profile.hasSmartTrainer ? "indoor" : "outdoor");
}

export function customSwapPreview(
  ctx: EngineContext,
  template: WorkoutTemplate,
  session: PlannedSession,
  week: TrainingWeek,
  profile: AthleteProfile,
): CustomSwapPreview {
  const variant = swapVariant(session, profile);
  const zeros = POWER_ZONES.map(() => 0);
  const plannedTemplate = ctx.lib.template(templateIdOf(session.kind));
  const planned: SwapSide = {
    name: sessionName(ctx, session),
    tss: session.plannedTSS,
    minutes: session.durationMinutes,
    isKey: session.isKey,
    zoneSeconds: isRideKind(session.kind)
      ? plannedTemplate
        ? templateZoneSeconds(plannedTemplate, variantOf(session.kind) ?? "outdoor")
        : zeros
      : zeros,
  };
  const replacement: SwapSide = {
    name: template.name,
    tss: tss(template, variant),
    minutes: durationMinutes(template, variant),
    isKey: isKeyCategory(template.category),
    zoneSeconds: templateZoneSeconds(template, variant),
  };
  const before = weekPlannedTSS(week);
  return {
    planned,
    replacement,
    weekTSSBefore: before,
    weekTSSAfter: before - (session.status === "skipped" ? 0 : session.plannedTSS) + replacement.tss,
    weekTarget: week.targetTSS,
    warnings: swapWarnings(ctx, replacement, template, session, week, profile),
  };
}

function swapWarnings(
  ctx: EngineContext,
  side: SwapSide,
  template: WorkoutTemplate,
  session: PlannedSession,
  week: TrainingWeek,
  profile: AthleteProfile,
): SwapWarning[] {
  const cal = ctx.cal;
  const warnings: SwapWarning[] = [];
  const others = week.sessions.filter((s) => s.id !== session.id && s.status !== "skipped" && s.status !== "missed");
  const on = (offset: number) => {
    const day = cal.addDays(session.date, offset);
    return others.filter((s) => cal.isSameDay(s.date, day));
  };
  if (side.isKey) {
    for (const [offset, before] of [
      [-1, true],
      [1, false],
    ] as const) {
      const neighbour = on(offset).find((s) => s.isKey);
      if (neighbour) warnings.push({ kind: "hardDaysBackToBack", neighbour: sessionName(ctx, neighbour), before });
    }
    if (on(-1).some((s) => isStrengthKind(s.kind))) warnings.push({ kind: "strengthDayBefore" });
    if (week.phase === "recovery" && (side.minutes > RECOVERY_WEEK_MINUTES || others.some((s) => s.isKey))) {
      warnings.push({ kind: "recoveryWeek" });
    }
  }
  const weekday = cal.weekday(session.date);
  let used = 0;
  for (const s of on(0)) if (s.status === "planned") used += s.durationMinutes;
  const room = (profile.availability[String(weekday)] ?? 0) - used;
  if (side.minutes > room) warnings.push({ kind: "longerThanDay", minutes: Math.max(0, room), weekday });
  const intensity = intensityFactor(template, swapVariant(session, profile));
  const needsRecovery = side.tss >= 100 || (intensity >= 0.85 && side.tss >= 30);
  if (
    side.tss >= session.plannedTSS * OVERDONE_SHARE &&
    needsRecovery &&
    on(1).some((s) => isRideKind(s.kind) && s.status === "planned")
  ) {
    warnings.push({ kind: "tomorrowEases" });
  }
  return warnings;
}

/** Puts the custom workout in the session's place, remembering what it was; an earlier swap keeps its first original. */
export function applyCustomSwap(
  ctx: EngineContext,
  template: WorkoutTemplate,
  sessionID: string,
  week: TrainingWeek,
  profile: AthleteProfile,
): TrainingWeek {
  const next = clone(week);
  const s = next.sessions.find((x) => x.id === sessionID);
  if (!s) return next;
  const variant = swapVariant(s, profile);
  const earlier = s.swap && s.swap.kind !== "move" ? s.swap : undefined;
  s.swap = {
    kind: "custom",
    groupID: ctx.newId(),
    originalKind: earlier?.originalKind ?? s.kind,
    originalDate: s.date,
    originalTSS: earlier?.originalTSS ?? s.plannedTSS,
    originalMinutes: earlier?.originalMinutes ?? s.durationMinutes,
    reason: template.name,
    at: ctx.now,
  };
  s.kind = rideKind(template.id, variant);
  s.durationMinutes = durationMinutes(template, variant);
  s.plannedTSS = tss(template, variant);
  s.isKey = isKeyCategory(template.category);
  return next;
}

const plannedFor = (s: PlannedSession, workoutID: string) => s.status === "planned" && isRideKind(s.kind) && s.kind.ride.templateID === workoutID;

/** An edited custom workout: every planned session it's swapped into takes its new load, length and hard-day flag. */
export function rescoreCustomSwaps(plan: TrainingPlan, template: WorkoutTemplate): TrainingPlan {
  const weeks = plan.weeks.map((week) => {
    if (!week.sessions.some((s) => plannedFor(s, template.id))) return week;
    const next = clone(week);
    for (const s of next.sessions.filter((x) => plannedFor(x, template.id))) {
      const variant = variantOf(s.kind) ?? "indoor";
      s.durationMinutes = durationMinutes(template, variant);
      s.plannedTSS = tss(template, variant);
      s.isKey = isKeyCategory(template.category);
    }
    return next;
  });
  return { ...plan, weeks };
}

/** A deleted custom workout: every planned session it was swapped into goes back to the plan's. */
export function dropCustomSwaps(ctx: EngineContext, plan: TrainingPlan, workoutID: string): TrainingPlan {
  const weeks = plan.weeks.map((week) => {
    let next = week;
    for (const s of week.sessions.filter((x) => plannedFor(x, workoutID))) next = revertSwap(ctx, s.id, next);
    return next;
  });
  return { ...plan, weeks };
}
