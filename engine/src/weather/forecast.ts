// The forecast and the rider's limits for riding outside (WeatherModels.swift and WeatherEvaluator.swift).
import type { Instant } from "../core/calendar";
import { addSeconds } from "../core/calendar";
import type { EngineContext } from "../core/context";
import type { PlannedSession, WeatherThresholds } from "../core/models";
import { round } from "../core/swift";

export const DEFAULT_WEATHER_THRESHOLDS: WeatherThresholds = { maxRainChance: 0.5, maxWindKph: 35, minTempC: 2, maxTempC: 32 };

export interface HourlyForecast {
  date: Instant;
  temperatureC: number;
  /** 0–1. */
  precipitationChance: number;
  precipitationMM: number;
  windSpeedKph: number;
  windGustKph: number;
  /** An SF Symbol name for the condition. */
  symbol: string;
  condition: string;
}

export type WeatherIssue =
  | { kind: "rain"; chance: number }
  | { kind: "wind"; kph: number }
  | { kind: "cold"; celsius: number }
  | { kind: "heat"; celsius: number };

export function weatherIssueTitle(issue: WeatherIssue): string {
  switch (issue.kind) {
    case "rain":
      return `${Math.trunc(round(issue.chance * 100))}% chance of rain`;
    case "wind":
      return `Wind ${Math.trunc(round(issue.kph))} km/h`;
    case "cold":
      return `${Math.trunc(round(issue.celsius))}° and cold`;
    case "heat":
      return `${Math.trunc(round(issue.celsius))}° and hot`;
  }
}

/** The forecast for one session's riding window and whether it's fit to ride. */
export interface WeatherVerdict {
  issues: WeatherIssue[];
  hours: HourlyForecast[];
}

export const verdictPasses = (v: WeatherVerdict): boolean => v.issues.length === 0;

/** When a session would start: evenings on weekdays, mornings at the weekend. */
export function startHour(ctx: EngineContext, date: Instant): number {
  return ctx.cal.weekday(date) >= 6 ? 9 : 17;
}

export function sessionWindow(ctx: EngineContext, session: PlannedSession): { start: Instant; end: Instant } {
  const start = ctx.cal.setTime(session.date, startHour(ctx, session.date));
  return { start, end: addSeconds(start, Math.max(session.durationMinutes, 30) * 60) };
}

/** Checks every forecast hour that overlaps the window against the thresholds; the worst hour counts. */
export function evaluateWindow(
  window: { start: Instant; end: Instant },
  forecast: readonly HourlyForecast[],
  thresholds: WeatherThresholds,
): WeatherVerdict {
  const hours = forecast.filter((h) => h.date < window.end && addSeconds(h.date, 3600) > window.start);
  if (hours.length === 0) return { issues: [], hours: [] };
  const issues: WeatherIssue[] = [];
  const rain = Math.max(...hours.map((h) => h.precipitationChance));
  if (rain > thresholds.maxRainChance) issues.push({ kind: "rain", chance: rain });
  const wind = Math.max(...hours.map((h) => h.windSpeedKph));
  if (wind > thresholds.maxWindKph) issues.push({ kind: "wind", kph: wind });
  const cold = Math.min(...hours.map((h) => h.temperatureC));
  if (cold < thresholds.minTempC) issues.push({ kind: "cold", celsius: cold });
  const heat = Math.max(...hours.map((h) => h.temperatureC));
  if (heat > thresholds.maxTempC) issues.push({ kind: "heat", celsius: heat });
  return { issues, hours };
}

export function evaluateSession(
  ctx: EngineContext,
  session: PlannedSession,
  forecast: readonly HourlyForecast[],
  thresholds: WeatherThresholds,
): WeatherVerdict {
  return evaluateWindow(sessionWindow(ctx, session), forecast, thresholds);
}

/** Outdoor sessions before `days` from today that the forecast reaches, each with its verdict, fit to ride or not. */
export function sessionOutlook(
  ctx: EngineContext,
  sessions: readonly PlannedSession[],
  forecast: readonly HourlyForecast[],
  thresholds: WeatherThresholds,
  days = 4,
): { session: PlannedSession; verdict: WeatherVerdict }[] {
  if (forecast.length === 0) return [];
  const horizon = addSeconds(ctx.cal.startOfDay(ctx.now), days * 86_400);
  const out: { session: PlannedSession; verdict: WeatherVerdict }[] = [];
  for (const session of sessions) {
    if (!(session.date < horizon && session.status === "planned" && "ride" in session.kind && session.kind.ride.variant === "outdoor")) continue;
    const verdict = evaluateSession(ctx, session, forecast, thresholds);
    if (verdict.hours.length > 0) out.push({ session, verdict });
  }
  return out;
}

/** Outdoor sessions before `days` from today whose forecast fails, in the order given (WeatherStore.flagged). */
export function flaggedSessions(
  ctx: EngineContext,
  sessions: readonly PlannedSession[],
  forecast: readonly HourlyForecast[],
  thresholds: WeatherThresholds,
  days = 4,
): { session: PlannedSession; verdict: WeatherVerdict }[] {
  return sessionOutlook(ctx, sessions, forecast, thresholds, days).filter(({ verdict }) => !verdictPasses(verdict));
}
