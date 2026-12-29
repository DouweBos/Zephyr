// The plan's own helpers (Plan.swift and the Weekday titles in Athlete.swift): weeks, days and sessions.
import type { Instant } from "../core/calendar";
import type { EngineContext } from "../core/context";
import type {
  AthleteProfile,
  PlannedSession,
  RideVariant,
  SessionKind,
  TrainingPhase,
  TrainingPlan,
  TrainingWeek,
} from "../core/models";
import { DEFAULT_AVAILABILITY } from "../core/models";

export const WEEKDAY_TITLES = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"] as const;

export function weekdayTitle(ctx: EngineContext, date: Instant): string {
  return WEEKDAY_TITLES[ctx.cal.weekday(date) - 1]!;
}

export const PHASE_TITLES: Record<TrainingPhase, string> = { base: "Base", build: "Build", recovery: "Recovery" };

export const isRideKind = (kind: SessionKind): kind is { ride: { templateID: string; variant: RideVariant } } =>
  "ride" in kind;
export const isStrengthKind = (kind: SessionKind): boolean => !isRideKind(kind);
export const templateIdOf = (kind: SessionKind): string => (isRideKind(kind) ? kind.ride.templateID : kind.strength.templateID);
export const variantOf = (kind: SessionKind): RideVariant | undefined => (isRideKind(kind) ? kind.ride.variant : undefined);
export const rideKind = (templateID: string, variant: RideVariant): SessionKind => ({ ride: { templateID, variant } });
export const strengthKind = (templateID: string): SessionKind => ({ strength: { templateID } });
export const isOutdoorRide = (session: PlannedSession): boolean => variantOf(session.kind) === "outdoor";

export function sameKind(a: SessionKind, b: SessionKind): boolean {
  return templateIdOf(a) === templateIdOf(b) && variantOf(a) === variantOf(b) && isRideKind(a) === isRideKind(b);
}

/** A planned session, as `PlannedSession(...)` makes one: planned, with a fresh id. */
export function newSession(
  ctx: EngineContext,
  s: Omit<PlannedSession, "id" | "status"> & { id?: string; status?: PlannedSession["status"] },
): PlannedSession {
  const session: PlannedSession = {
    id: s.id ?? ctx.newId(),
    date: s.date,
    kind: s.kind,
    plannedTSS: s.plannedTSS,
    durationMinutes: s.durationMinutes,
    status: s.status ?? "planned",
    isKey: s.isKey,
  };
  if (s.activityID !== undefined) session.activityID = s.activityID;
  if (s.swap !== undefined) session.swap = s.swap;
  if (s.note !== undefined) session.note = s.note;
  if (s.nudgedHarder !== undefined) session.nudgedHarder = s.nudgedHarder;
  return session;
}

/** `TrainingWeek.id`: its Monday as `YYYY-MM-DD`. */
export function weekId(ctx: EngineContext, week: TrainingWeek): string {
  return ctx.cal.day(week.start);
}

export function weekPlannedTSS(week: TrainingWeek): number {
  let total = 0;
  for (const s of week.sessions) if (s.status !== "skipped") total += s.plannedTSS;
  return total;
}

export function weekPlannedMinutes(week: TrainingWeek): number {
  let total = 0;
  for (const s of week.sessions) if (s.status !== "skipped") total += s.durationMinutes;
  return total;
}

export function sessionsOn(ctx: EngineContext, week: TrainingWeek, date: Instant): PlannedSession[] {
  return week.sessions.filter((s) => ctx.cal.isSameDay(s.date, date));
}

export function weekContains(ctx: EngineContext, week: TrainingWeek, date: Instant): boolean {
  const days = ctx.cal.daysBetween(week.start, date);
  return days >= 0 && days < 7;
}

export function weekDays(ctx: EngineContext, week: TrainingWeek): Instant[] {
  return [0, 1, 2, 3, 4, 5, 6].map((d) => ctx.cal.addDays(week.start, d));
}

export function weekContaining(ctx: EngineContext, plan: TrainingPlan, date: Instant): TrainingWeek | undefined {
  return plan.weeks.find((w) => weekContains(ctx, w, date));
}

export function sessionById(plan: TrainingPlan, id: string): PlannedSession | undefined {
  for (const w of plan.weeks) for (const s of w.sessions) if (s.id === id) return s;
  return undefined;
}

/** `TrainingPlan.update`: replaces the week with the same id, or adds it in date order. */
export function updatePlan(ctx: EngineContext, plan: TrainingPlan, week: TrainingWeek): TrainingPlan {
  const id = weekId(ctx, week);
  const index = plan.weeks.findIndex((w) => weekId(ctx, w) === id);
  const weeks = [...plan.weeks];
  if (index >= 0) weeks[index] = week;
  else {
    weeks.push(week);
    sortByDate(weeks, (w) => w.start);
  }
  return { ...plan, weeks };
}

export function emptyPlan(ctx: EngineContext, anchor: Instant, id = "plan"): TrainingPlan {
  return { id, anchor, weeks: [], updatedAt: ctx.now };
}

/** Swift's `sort { $0.date < $1.date }`, stable, in place. */
export function sortByDate<T>(items: T[], date: (t: T) => Instant): void {
  const sorted = [...items].sort((a, b) => (date(a) < date(b) ? -1 : date(b) < date(a) ? 1 : 0));
  for (let i = 0; i < items.length; i++) items[i] = sorted[i]!;
}

/** A deep copy: the engine's records are plain JSON, and Swift's are values. */
export function clone<T>(value: T): T {
  return JSON.parse(JSON.stringify(value)) as T;
}

/** `AthleteProfile(...)` with its defaults, for sample plans and tests. */
export function defaultProfile(ctx: EngineContext, overrides: Partial<AthleteProfile> = {}): AthleteProfile {
  return {
    name: "Rider",
    focus: "allRound",
    weeklyHours: 8,
    availability: { ...DEFAULT_AVAILABILITY },
    equipment: "home",
    hasSmartTrainer: true,
    weightKg: 72,
    maxHeartRate: 188,
    restingHeartRate: 52,
    strengthPerWeek: 2,
    weather: { maxRainChance: 0.5, maxWindKph: 35, minTempC: 2, maxTempC: 32 },
    updatedAt: ctx.now,
    ...overrides,
  };
}

/** Every week day's minutes, Monday to Sunday. */
export function weekdayMinutes(profile: AthleteProfile): number[] {
  return [1, 2, 3, 4, 5, 6, 7].map((d) => profile.availability[String(d)] ?? 0);
}
