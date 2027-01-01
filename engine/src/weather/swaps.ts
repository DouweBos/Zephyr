// One-tap alternatives for an outdoor session the weather rules out (SwapAdvisor.swift), and undoing any swap.
import type { Instant } from "../core/calendar";
import type { EngineContext } from "../core/context";
import type { AthleteProfile, PlannedSession, SessionSwap, StrengthPhase, SwapKind, TrainingWeek } from "../core/models";
import { isKeyCategory } from "../core/models";
import { closestStrength, estimatedTSS, strengthMinutes } from "../library/strength";
import { durationMinutes, tss } from "../library/workout";
import { plansStrength } from "../planning/periodization";
import { clone, isOutdoorRide, isRideKind, rideKind, sessionsOn, strengthKind, templateIdOf, weekDays } from "../planning/plan";
import { evaluateSession, type WeatherVerdict, verdictPasses, type HourlyForecast } from "./forecast";

export type SwapOption =
  | { kind: "indoor" }
  | { kind: "strength"; templateID: string; tss: number }
  | { kind: "move"; to: Instant; verdict: WeatherVerdict };

export function swapOptionId(ctx: EngineContext, option: SwapOption): string {
  switch (option.kind) {
    case "indoor":
      return "indoor";
    case "strength":
      return `strength-${option.templateID}`;
    case "move":
      return `move-${ctx.cal.day(option.to)}`;
  }
}

/** In the order the card shows them: indoor first when there's a trainer, then strength when opted in, then a drier day. */
export function swapOptions(
  ctx: EngineContext,
  session: PlannedSession,
  week: TrainingWeek,
  profile: AthleteProfile,
  forecast: readonly HourlyForecast[],
  today: Instant,
): SwapOption[] {
  const cal = ctx.cal;
  if (!isOutdoorRide(session) || session.status !== "planned") return [];
  const options: SwapOption[] = [];
  if (profile.hasSmartTrainer) options.push({ kind: "indoor" });
  const phase: StrengthPhase = week.phase === "base" ? "foundation" : "maintenance";
  const strength = plansStrength(profile) ? closestStrength(ctx.lib, session.plannedTSS, phase) : undefined;
  if (strength) options.push({ kind: "strength", templateID: strength.id, tss: estimatedTSS(strength) });
  for (const day of weekDays(ctx, week)) {
    if (!(day > session.date && cal.startOfDay(day) >= cal.startOfDay(today))) continue;
    const minutes = profile.availability[String(cal.weekday(day))] ?? 0;
    if (!(minutes >= session.durationMinutes)) continue;
    const others = sessionsOn(ctx, week, day).filter((s) => s.status === "planned");
    if (session.isKey && others.some((s) => s.isKey)) continue;
    const verdict = evaluateSession(ctx, { ...session, date: day }, forecast, profile.weather);
    if (verdictPasses(verdict) && verdict.hours.length > 0) {
      options.push({ kind: "move", to: day, verdict });
      break;
    }
  }
  return options;
}

/** Applies a swap, recording on every session it touches what it was before. */
export function applySwap(
  ctx: EngineContext,
  option: SwapOption,
  sessionID: string,
  week: TrainingWeek,
  reason: string,
  profile: AthleteProfile,
): TrainingWeek {
  const cal = ctx.cal;
  const next = clone(week);
  const index = next.sessions.findIndex((s) => s.id === sessionID);
  if (index < 0) return next;
  const original = { ...next.sessions[index]! };
  const group = ctx.newId();
  const record = (s: PlannedSession, kind: SwapKind): SessionSwap => ({
    kind,
    groupID: group,
    originalKind: s.kind,
    originalDate: s.date,
    originalTSS: s.plannedTSS,
    originalMinutes: s.durationMinutes,
    reason,
    at: ctx.now,
  });
  const target = next.sessions[index]!;
  switch (option.kind) {
    case "indoor": {
      const template = ctx.lib.template(templateIdOf(original.kind));
      if (!template) return next;
      target.swap = record(original, "indoor");
      target.kind = rideKind(template.id, "indoor");
      target.durationMinutes = durationMinutes(template, "indoor");
      target.plannedTSS = tss(template, "indoor");
      break;
    }
    case "strength": {
      const template = ctx.lib.strengthSession(option.templateID);
      if (!template) return next;
      target.swap = record(original, "strength");
      target.kind = strengthKind(option.templateID);
      target.durationMinutes = strengthMinutes(template);
      target.plannedTSS = option.tss;
      target.isKey = false;
      break;
    }
    case "move": {
      for (const other of next.sessions) {
        if (!(cal.isSameDay(other.date, option.to) && other.status === "planned")) continue;
        const moved = { ...other };
        other.swap = record(moved, "move");
        other.date = original.date;
        const template = ctx.lib.template(templateIdOf(moved.kind));
        if (isOutdoorRide(moved) && profile.hasSmartTrainer && template) {
          other.kind = rideKind(template.id, "indoor");
          other.durationMinutes = durationMinutes(template, "indoor");
          other.plannedTSS = tss(template, "indoor");
        }
      }
      target.swap = record(original, "move");
      target.date = cal.startOfDay(option.to);
      break;
    }
  }
  return next;
}

/** Undoes the swap `sessionID` took part in, restoring every session in the same swap. */
export function revertSwap(ctx: EngineContext, sessionID: string, week: TrainingWeek): TrainingWeek {
  const next = clone(week);
  const group = next.sessions.find((s) => s.id === sessionID)?.swap?.groupID;
  if (group === undefined) return next;
  for (const s of next.sessions) {
    const swap = s.swap;
    if (!swap || swap.groupID !== group) continue;
    s.kind = swap.originalKind;
    s.date = swap.originalDate;
    s.plannedTSS = swap.originalTSS;
    s.durationMinutes = swap.originalMinutes;
    s.isKey = isRideKind(swap.originalKind) ? isKeyCategory(ctx.lib.template(templateIdOf(swap.originalKind))?.category ?? "recovery") : false;
    delete s.swap;
  }
  return next;
}
