// A rider's engine inputs read from D1, and the engine's answers written back: the backend's stand-in for TrainingStore.
import {
  type Activity,
  type AthleteProfile,
  assessReadiness,
  breakDays,
  bundledLibrary,
  type CustomWorkout,
  customTemplate,
  defaultProfile,
  type EngineContext,
  ENGINE_VERSION,
  estimateCriticalPowerFrom,
  fatigueTimeConstant,
  type Feeling,
  feelingOn,
  fitFatigueDays,
  type FitnessPoint,
  fitnessSeries,
  fromMs,
  type HealthMarker,
  type HealthReadings,
  assessHealth,
  HEALTH_MARKER_KINDS,
  type HealthMarkerKind,
  type HealthReading,
  Library,
  type Readiness,
  type Soreness,
  sorenessOn,
  TrainingCalendar,
  type TrainingPlan,
  type TrainingState,
} from "@zephyr/engine";
import type { Env } from "../env";
import { changeStatement, latestRevision } from "./store";
import type { TrainingArea } from "./weather";

/** Derived from their own tables on every read, so never kept as profile fields. */
export const DERIVED_FIELDS = new Set(["checkIns", "soreness", "health", "updatedAt"]);
export const PROFILE_KEYS = new Set(Object.keys(defaultProfile({ now: "2001-01-01T00:00:00Z" } as EngineContext)).concat([
  "trainingTimes", "sex", "ftpOverride", "ftpSetAt", "plansTests", "thresholdHeartRateOverride", "fatigueDays", "breaks",
  "comebackBreak", "ftpPredictions", "maxSustainableFamilies", "rpeCalibration", "look", "trainingBias", "trainsLimiter",
  "limiterFocus", "limiterUntil", "limiterEnded",
]));
const CHECKIN_DAYS = 14;
const HEALTH_DAYS = 40;

export interface Rider {
  userId: string;
  ctx: EngineContext;
  state: TrainingState;
  revision: number;
  timeZone: string;
  area?: TrainingArea;
  activities: Activity[];
  customWorkouts: CustomWorkout[];
  /** Each Health marker against its baseline, when the iPhone sent any daily summaries. */
  health?: Record<HealthMarkerKind, HealthReading>;
}

/** What the app derives from the rider's history before every planner call (TrainingStore.recompute). */
export interface Derived {
  ftp: number;
  eFTP: number;
  fatigueDays: number;
  series: FitnessPoint[];
  today?: FitnessPoint;
  feeling?: Feeling;
  soreness?: Soreness;
  health: HealthMarker[];
  readiness?: Readiness;
}

export function validZone(tz: unknown): string {
  if (typeof tz !== "string") return "UTC";
  try {
    new Intl.DateTimeFormat("en-US", { timeZone: tz });
    return tz;
  } catch {
    return "UTC";
  }
}

export const nowInstant = (ms: number) => fromMs(Math.floor(ms / 1000) * 1000);

export function engineContext(timeZone: string, nowMs: number, customWorkouts: readonly CustomWorkout[] = []): EngineContext {
  const lib = new Library(bundledLibrary());
  lib.register(customWorkouts.flatMap((w) => customTemplate(w) ?? []));
  return { lib, cal: new TrainingCalendar(validZone(timeZone)), now: nowInstant(nowMs), newId: () => crypto.randomUUID() };
}

export async function loadCustomWorkouts(env: Env, userId: string): Promise<CustomWorkout[]> {
  const { results } = await env.DB.prepare(
    "SELECT payload FROM custom_workouts WHERE user_id = ? AND deleted = 0 AND payload IS NOT NULL ORDER BY id",
  )
    .bind(userId)
    .all<{ payload: string }>();
  return results.map((r) => JSON.parse(r.payload) as CustomWorkout);
}

export async function loadActivities(env: Env, userId: string): Promise<Activity[]> {
  const { results } = await env.DB.prepare(
    "SELECT summary FROM activities WHERE user_id = ? AND summary IS NOT NULL ORDER BY started_at, id",
  )
    .bind(userId)
    .all<{ summary: string }>();
  return results.map((r) => JSON.parse(r.summary) as Activity);
}

export async function loadRider(env: Env, userId: string, nowMs: number): Promise<Rider> {
  const db = env.DB;
  const [fields, planRow, revision, customWorkouts, activities] = await Promise.all([
    db.prepare("SELECT field, value FROM profile_fields WHERE user_id = ?").bind(userId).all<{ field: string; value: string }>(),
    db.prepare("SELECT plan FROM plan_state WHERE user_id = ?").bind(userId).first<{ plan: string }>(),
    latestRevision(env, userId),
    loadCustomWorkouts(env, userId),
    loadActivities(env, userId),
  ]);
  const values: Record<string, unknown> = {};
  for (const r of fields.results) values[r.field] = JSON.parse(r.value);
  const timeZone = validZone(values.timeZone);
  const ctx = engineContext(timeZone, nowMs, customWorkouts);
  const overrides: Partial<AthleteProfile> = {};
  for (const [k, v] of Object.entries(values)) {
    if (PROFILE_KEYS.has(k) && !DERIVED_FIELDS.has(k) && v !== null) (overrides as Record<string, unknown>)[k] = v;
  }
  const profile = defaultProfile(ctx, overrides);
  const health = await addCheckInsAndHealth(env, userId, ctx, profile);
  const plan: TrainingPlan = planRow
    ? (JSON.parse(planRow.plan) as TrainingPlan)
    : { id: "plan", anchor: ctx.cal.startOfWeek(ctx.now), weeks: [], updatedAt: ctx.now };
  const area = values.trainingArea as TrainingArea | undefined;
  return {
    userId,
    ctx,
    state: { profile, plan, onboarded: values.onboarded === true },
    revision: revision.revision,
    timeZone,
    ...(area && typeof area.latitude === "number" && typeof area.longitude === "number" ? { area } : {}),
    activities,
    customWorkouts,
    ...(health ? { health } : {}),
  };
}

/**
 * Check-ins from their table, and today's Health markers from the iPhone's daily summaries against their own baseline;
 * answers each marker's reading, or nothing with no summaries on record.
 */
async function addCheckInsAndHealth(
  env: Env,
  userId: string,
  ctx: EngineContext,
  profile: AthleteProfile,
): Promise<Record<HealthMarkerKind, HealthReading> | undefined> {
  const cal = ctx.cal;
  const today = cal.startOfDay(ctx.now);
  const since = (days: number) => cal.day(cal.addDays(today, -days));
  const [checkins, health] = await Promise.all([
    env.DB.prepare("SELECT day, answers FROM checkins WHERE user_id = ? AND day >= ? ORDER BY day")
      .bind(userId, since(CHECKIN_DAYS))
      .all<{ day: string; answers: string }>(),
    env.DB.prepare("SELECT day, hrv_ms, resting_hr, sleep_s FROM health_days WHERE user_id = ? AND day >= ? ORDER BY day")
      .bind(userId, since(HEALTH_DAYS))
      .all<{ day: string; hrv_ms: number | null; resting_hr: number | null; sleep_s: number | null }>(),
  ]);
  for (const r of checkins.results) {
    const a = JSON.parse(r.answers) as { feeling?: number; soreness?: number };
    if (typeof a.feeling === "number") (profile.checkIns ??= {})[r.day] = a.feeling;
    if (typeof a.soreness === "number") (profile.soreness ??= {})[r.day] = a.soreness;
  }
  const readings: HealthReadings = { hrv: [], restingHeartRate: [], sleep: [] };
  for (const r of health.results) {
    const start = cal.dayStart(r.day);
    // The iPhone sends one source's HRV a day, so the summaries carry no source of their own.
    if (r.hrv_ms !== null) readings.hrv.push({ date: cal.setTime(start, 7), value: r.hrv_ms });
    if (r.resting_hr !== null) readings.restingHeartRate.push({ date: cal.setTime(start, 7), value: r.resting_hr });
    if (r.sleep_s !== null) readings.sleep.push({ date: start, asleep: r.sleep_s });
  }
  const assessed = assessHealth(ctx, readings, ctx.now, new Set(breakDays(ctx, profile, ctx.now)));
  const markers = HEALTH_MARKER_KINDS.flatMap((k) => (assessed[k].state === "ready" ? [assessed[k].marker] : []));
  // Only from the days on record: none left (Health turned off) means none in the profile.
  if (markers.length > 0) profile.health = { [cal.day(today)]: markers };
  else delete profile.health;
  return health.results.length > 0 ? assessed : undefined;
}

export function derive(rider: Rider): Derived {
  const { ctx, activities, state } = rider;
  const profile = state.profile;
  const eFTP = estimateCriticalPowerFrom(ctx, activities).eFTP;
  const ftp = (profile.ftpOverride ?? 0) > 0 ? profile.ftpOverride! : eFTP > 0 ? eFTP : 200;
  const fatigueDays = profile.fatigueDays === undefined ? (fitFatigueDays(ctx, activities) ?? 7) : fatigueTimeConstant(profile);
  const series = fitnessSeries(ctx, activities, activities[0]?.startDate ?? ctx.now, ctx.now, { fatigueDays });
  const feeling = feelingOn(ctx, profile, ctx.now);
  const soreness = sorenessOn(ctx, profile, ctx.now);
  const health = profile.health?.[ctx.cal.day(ctx.now)] ?? [];
  const readiness = assessReadiness(series, feeling, soreness, health);
  return {
    ftp,
    eFTP,
    fatigueDays,
    series,
    ...(series.length > 0 ? { today: series[series.length - 1] } : {}),
    ...(feeling !== undefined ? { feeling } : {}),
    ...(soreness !== undefined ? { soreness } : {}),
    health,
    ...(readiness ? { readiness } : {}),
  };
}

export const replanInputs = (rider: Rider, d: Derived) => ({
  activities: rider.activities,
  fitness: d.today?.fitness ?? 0,
  ...(d.readiness ? { readiness: d.readiness.level } : {}),
});

/** The profile fields the engine changed (breaks, nudges, limiter, FTP stamp…), stamped now so they win over older client writes. */
export function profileWrites(env: Env, userId: string, before: AthleteProfile, after: AthleteProfile, nowMs: number): D1PreparedStatement[] {
  const keys = new Set([...Object.keys(before), ...Object.keys(after)]);
  const out: D1PreparedStatement[] = [];
  for (const k of keys) {
    if (DERIVED_FIELDS.has(k)) continue;
    const a = (before as unknown as Record<string, unknown>)[k];
    const b = (after as unknown as Record<string, unknown>)[k];
    if (JSON.stringify(a) === JSON.stringify(b)) continue;
    out.push(fieldWrite(env, userId, k, b ?? null, nowMs));
  }
  return out;
}

/** The training area kept only to about 11 km, whatever a client sends: an area, never the rider's door. */
export function coarseArea<T extends { latitude: number; longitude: number }>(area: T): T {
  const round = (x: number) => Math.round(x * 10) / 10;
  return { ...area, latitude: round(area.latitude), longitude: round(area.longitude) };
}

export function fieldWrite(env: Env, userId: string, field: string, value: unknown, nowMs: number): D1PreparedStatement {
  return env.DB.prepare(
    `INSERT INTO profile_fields (user_id, field, value, updated_at) VALUES (?, ?, ?, ?)
     ON CONFLICT(user_id, field) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at`,
  ).bind(userId, field, JSON.stringify(value), nowMs);
}


/** How many revisions back Undo can reach. */
export const UNDO_DEPTH = 30;

/** A new revision: the whole plan, its sessions by day, and a change for devices to refresh from. */
export function revisionWrites(
  env: Env,
  rider: Rider,
  plan: TrainingPlan,
  reason: string,
  nowMs: number,
): { revision: number; statements: D1PreparedStatement[] } {
  const db = env.DB;
  const revision = rider.revision + 1;
  const statements = [
    db.prepare("INSERT INTO plan_revisions (user_id, revision, engine_version, reason, created_at, plan) VALUES (?, ?, ?, ?, ?, ?)")
      .bind(rider.userId, revision, ENGINE_VERSION, reason, nowMs, JSON.stringify(plan)),
    // Undo reaches back a few changes, not the whole history.
    db.prepare("UPDATE plan_revisions SET plan = NULL WHERE user_id = ? AND revision <= ?").bind(rider.userId, revision - UNDO_DEPTH),
    db.prepare(
      `INSERT INTO plan_state (user_id, revision, plan, updated_at) VALUES (?, ?, ?, ?)
       ON CONFLICT(user_id) DO UPDATE SET revision = excluded.revision, plan = excluded.plan, updated_at = excluded.updated_at`,
    ).bind(rider.userId, revision, JSON.stringify(plan), nowMs),
    db.prepare("DELETE FROM plan_sessions WHERE user_id = ?").bind(rider.userId),
    ...plan.weeks.flatMap((w) =>
      w.sessions.map((s) =>
        db.prepare("INSERT INTO plan_sessions (user_id, id, day, revision, session) VALUES (?, ?, ?, ?, ?)")
          .bind(rider.userId, s.id, rider.ctx.cal.day(s.date), revision, JSON.stringify(s)),
      ),
    ),
    changeStatement(env, rider.userId, "plan", String(revision), nowMs),
  ];
  return { revision, statements };
}

/** Ids of sessions added, removed or changed between two plans. */
export function changedSessions(before: TrainingPlan, after: TrainingPlan): string[] {
  const index = (p: TrainingPlan) => new Map(p.weeks.flatMap((w) => w.sessions.map((s) => [s.id, JSON.stringify(s)] as const)));
  const a = index(before);
  const b = index(after);
  const ids = new Set([...a.keys(), ...b.keys()]);
  return [...ids].filter((id) => a.get(id) !== b.get(id)).sort();
}
