// Helpers for the metrics rule tests, which port ZephyrKit's tests with the training calendar in Amsterdam.
import {
  type Activity,
  type AthleteProfile,
  bundledLibrary,
  counterIds,
  type EngineContext,
  fromMs,
  type Instant,
  TrainingCalendar,
} from "../../src/index";

export const cal = new TrainingCalendar("Europe/Amsterdam");

export function ctxAt(now: Instant = "2026-01-01T00:00:00Z"): EngineContext {
  return { lib: bundledLibrary(), cal, now, newId: counterIds() };
}

/** `Date(timeIntervalSince1970:)`. */
export const epoch = (seconds: number): Instant => fromMs(seconds * 1000);

export function ride(id: string, startDate: Instant, extra: Partial<Activity> = {}): Activity {
  return { id, source: "zephyr", name: "Ride", sport: "ride", startDate, durationSec: 3600, laps: [], ...extra };
}

/** `AthleteProfile()` with Swift's defaults, as the tests use it. */
export function profile(extra: Partial<AthleteProfile> = {}): AthleteProfile {
  return {
    name: "Rider",
    focus: "allRound",
    weeklyHours: 8,
    availability: { "1": 0, "2": 75, "3": 60, "4": 75, "5": 45, "6": 180, "7": 150 },
    equipment: "home",
    hasSmartTrainer: true,
    weightKg: 72,
    maxHeartRate: 188,
    restingHeartRate: 52,
    strengthPerWeek: 2,
    weather: { maxRainChance: 0.6, maxWindKph: 35, minTempC: 2, maxTempC: 32 },
    updatedAt: "2026-01-01T00:00:00Z",
    ...extra,
  };
}

/** The fixture rider (Fixtures.athlete). */
export const sam = profile({ name: "Sam", weeklyHours: 9, weightKg: 71, maxHeartRate: 189, restingHeartRate: 48 });
