// Helpers for the planning rule tests, which port ZephyrKit's planning tests with the training calendar in Amsterdam.
import {
  type Activity,
  type AthleteProfile,
  bundledLibrary,
  counterIds,
  defaultProfile,
  type EngineContext,
  fromMs,
  type Instant,
  type Library,
  type PlannedSession,
  templateIdOf,
  TrainingCalendar,
  type TrainingWeek,
  type WorkoutTemplate,
} from "../../src/index";

export const cal = new TrainingCalendar("Europe/Amsterdam");

/** The tests' Monday: the week of `Date(timeIntervalSince1970: 1_767_000_000)`. */
export const monday: Instant = cal.startOfWeek(fromMs(1_767_000_000_000));

export function ctxAt(now: Instant = monday, lib: Library = bundledLibrary()): EngineContext {
  return { lib, cal, now, newId: counterIds() };
}

export const ctx = ctxAt();

/** `AthleteProfile(...)` with Swift's defaults. */
export const athlete = (overrides: Partial<AthleteProfile> = {}): AthleteProfile => defaultProfile(ctx, overrides);

/** Fixtures.athlete. */
export const sam: AthleteProfile = athlete({
  name: "Sam",
  focus: "allRound",
  weeklyHours: 9,
  equipment: "home",
  hasSmartTrainer: true,
  weightKg: 71,
  maxHeartRate: 189,
  restingHeartRate: 48,
  strengthPerWeek: 2,
});

export const hours = (n: number) => n * 3600;
export const day = (offset: number, from: Instant = monday): Instant => cal.addDays(from, offset);
export const at = (date: Instant, seconds: number): Instant => fromMs(Date.parse(date) + seconds * 1000);

export function activity(id: string, startDate: Instant, durationSec: number, extra: Partial<Activity> = {}): Activity {
  return { id, source: "strava", name: "Ride", sport: "ride", startDate, durationSec, laps: [], ...extra };
}

export const keys = (week: TrainingWeek) => week.sessions.filter((s) => s.isKey);
export const firstKey = (week: TrainingWeek) => keys(week).reduce((a, b) => (b.date < a.date ? b : a));
export const dayIndex = (date: Instant) => cal.daysBetween(monday, date);

export function templateOf(c: EngineContext, s: PlannedSession): WorkoutTemplate | undefined {
  return "ride" in s.kind ? c.lib.template(templateIdOf(s.kind)) : undefined;
}

export const templates = (c: EngineContext, week: TrainingWeek) =>
  week.sessions.map((s) => c.lib.template(templateIdOf(s.kind))).filter((t): t is WorkoutTemplate => !!t);
