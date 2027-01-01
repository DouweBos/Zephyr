// Weather verdicts and swaps (spec/components/weather-swap-card.md), ported from WeatherTests.swift.
import { describe, expect, it } from "vitest";
import {
  applySwap,
  closestStrength,
  DEFAULT_WEATHER_THRESHOLDS,
  estimatedTSS,
  evaluateSession,
  flaggedSessions,
  type HourlyForecast,
  type PlannedSession,
  revertSwap,
  rideKind,
  secondsBetween,
  sessionWindow,
  type SwapOption,
  swapOptions,
  type TrainingWeek,
  variantOf,
} from "../src/index";
import { at, cal, ctx, ctxAt, day, monday, sam } from "./support/planning";

const saturday = day(5);
const sunday = day(6);
const thresholds = DEFAULT_WEATHER_THRESHOLDS;

function hours(on: string, rain: number, wind = 10, temp = 12): HourlyForecast[] {
  return Array.from({ length: 24 }, (_, h) => ({
    date: at(cal.startOfDay(on), h * 3600),
    temperatureC: temp,
    precipitationChance: rain,
    precipitationMM: 0,
    windSpeedKph: wind,
    windGustKph: wind * 1.4,
    symbol: "cloud",
    condition: "",
  }));
}

const session = (on: string, id = "s"): PlannedSession => ({
  id,
  date: cal.startOfDay(on),
  kind: rideKind("end-120", "outdoor"),
  plannedTSS: 90,
  durationMinutes: 120,
  status: "planned",
  isKey: false,
});

const week = (sessions: PlannedSession[]): TrainingWeek => ({
  start: monday,
  phase: "base",
  cycle: 1,
  weekInCycle: 1,
  targetTSS: 400,
  sessions,
});

describe("weather", () => {
  it("evaluatorFlagsEachThreshold", () => {
    const s = session(saturday);
    expect(evaluateSession(ctx, s, hours(saturday, 0.1), thresholds).issues).toEqual([]);
    expect(evaluateSession(ctx, s, hours(saturday, 0.8), thresholds).issues).toEqual([{ kind: "rain", chance: 0.8 }]);
    const all = evaluateSession(ctx, s, hours(saturday, 0, 50, -3), thresholds).issues;
    expect(all).toContainEqual({ kind: "wind", kph: 50 });
    expect(all).toContainEqual({ kind: "cold", celsius: -3 });
    expect(evaluateSession(ctx, s, hours(saturday, 0, 10, 36), thresholds).issues).toEqual([{ kind: "heat", celsius: 36 }]);
  });

  it("weekendWindowIsMorning", () => {
    const window = sessionWindow(ctx, session(saturday));
    expect(window.start).toBe(cal.setTime(saturday, 9));
    expect(secondsBetween(window.start, window.end)).toBe(7200);
  });

  it("optionsOfferIndoorStrengthAndADrierDay", () => {
    const s = session(saturday);
    const forecast = [...hours(saturday, 0.9), ...hours(sunday, 0.05)];
    expect(swapOptions(ctx, s, week([s]), sam, forecast, monday).map((o) => o.kind)).toEqual(["indoor", "strength", "move"]);
    expect(swapOptions(ctx, s, week([s]), { ...sam, hasSmartTrainer: false }, forecast, monday)[0]?.kind).toBe("strength");
  });

  it("optionsOfferNoStrengthWhenOptedOut", () => {
    const s = session(saturday);
    const forecast = [...hours(saturday, 0.9), ...hours(sunday, 0.05)];
    expect(swapOptions(ctx, s, week([s]), { ...sam, strengthPerWeek: 0 }, forecast, monday).map((o) => o.kind)).toEqual(["indoor", "move"]);
  });

  it("swapsAreReversible", () => {
    const s = session(saturday);
    const other: PlannedSession = { ...session(sunday, "o"), kind: rideKind("end-90", "outdoor"), plannedTSS: 60, durationMinutes: 90 };
    const w = week([s, other]);
    const options: SwapOption[] = [
      { kind: "indoor" },
      { kind: "strength", templateID: "str-foundation-a", tss: 40 },
      { kind: "move", to: sunday, verdict: { issues: [], hours: [] } },
    ];
    for (const option of options) {
      const swapped = applySwap(ctx, option, s.id, w, "Rain", sam);
      expect(swapped).not.toEqual(w);
      expect(swapped.sessions.find((x) => x.id === s.id)?.swap?.kind).toBe(option.kind);
      expect(revertSwap(ctx, s.id, swapped)).toEqual(w);
    }
    const indoor = applySwap(ctx, { kind: "indoor" }, s.id, w, "Rain", sam);
    expect(variantOf(indoor.sessions[0]!.kind)).toBe("indoor");
    expect(indoor.sessions[0]!.durationMinutes).toBeLessThan(120);
  });

  it("strengthSwapIsLoadEquivalent", () => {
    const pick = closestStrength(ctx.lib, 45, "foundation")!;
    expect(Math.abs(estimatedTSS(pick) - 45)).toBeLessThan(25);
  });

  it("flagsOutdoorSessionsInTheNextFourDays", () => {
    // WeatherStore.flagged: outdoor, planned, within four days of now, with a failing verdict.
    const c = ctxAt(at(day(3), 8 * 3600));
    const wet = [day(3), saturday, sunday, day(7), day(8)].flatMap((d) => hours(d, 0.9));
    const sessions = [
      session(day(3), "thu"),
      { ...session(saturday, "sat"), kind: rideKind("end-120", "indoor") },
      session(sunday, "sun"),
      session(day(8), "far"),
    ];
    expect(flaggedSessions(c, sessions, wet, thresholds).map((f) => f.session.id)).toEqual(["thu", "sun"]);
    expect(flaggedSessions(c, sessions, [], thresholds)).toEqual([]);
  });
});
