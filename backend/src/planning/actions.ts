// Writes besides plan ops that replan, each run inside the rider's lock: onboarding, a check-in, a strength log, a
// ride from a device or a provider, a ride's FIT, a rating and a deletion.
import type { ActivityUpload, Checkin, Onboarding, Plan, SessionReviewView, StrengthUpload } from "@zephyr/api";
import {
  type Activity,
  type AthleteProfile,
  completeOnboarding,
  dropCustomSwaps,
  computeProgression,
  equipmentMoment,
  garageShop,
  keepOwnedBike,
  type Purchase,
  defaultProfile,
  type Feeling,
  fitRPECalibration,
  fromMs,
  hasPower,
  isNotableMoment,
  judgeRide,
  type PlannedSession,
  type ProgressMoment,
  progressMoment,
  recordCheckIn,
  refreshPlan,
  rescoreCustomSwaps,
  scoreActivity,
  toMs,
  type TrainingState,
  updateProfile,
} from "@zephyr/engine";
import { riderName, segmentBestWrites, withoutTraces } from "../segments";
import type { Env } from "../env";
import { loadPurchases } from "../garage";
import { HttpError } from "../http";
import { notifyRider } from "../push";
import { withStoredFIT } from "./fitRide";
import { commit, limiterFocus, planAt } from "./ops";
import { sessionReview } from "./review";
import { coarseArea, derive, engineContext, fieldWrite, loadRider, PROFILE_KEYS, replanInputs, type Rider, validZone } from "./state";
import { changeStatement } from "./store";

export type LockAction =
  | { kind: "onboarding"; body: Onboarding }
  | { kind: "checkin"; body: Checkin }
  | { kind: "strength"; id: string; body: StrengthUpload }
  | { kind: "activity"; body: ActivityUpload }
  | { kind: "rate"; id: string; sessionRPE: number }
  | { kind: "deleteActivity"; id: string }
  | { kind: "import"; activities: Activity[] }
  | { kind: "fit"; id: string }
  | { kind: "customWorkout"; id: string; deleted: boolean };

/** What every write that replans answers: the sessions it changed, what the replan said about them, and the plan after it. */
export interface ReplanAnswer {
  changed: string[];
  messages: string[];
  plan: Plan;
  activity?: Activity;
  added?: number;
  /** For a ride from a device: the server's verdict on its session, and what it earned. */
  review?: SessionReviewView | null;
  progress?: ProgressMoment;
}

/** Onboarding's first plan, from the rider's answers over the defaults, anchored on this week in their time zone. */
async function onboard(env: Env, userId: string, body: Onboarding, nowMs: number): Promise<ReplanAnswer> {
  const loaded = await loadRider(env, userId, nowMs);
  const timeZone = validZone(body.timeZone);
  const ctx = engineContext(timeZone, nowMs, loaded.customWorkouts);
  const rider: Rider = { ...loaded, ctx, timeZone };
  const overrides: Record<string, unknown> = {};
  for (const [k, v] of Object.entries(body.profile)) if (PROFILE_KEYS.has(k) && v !== null) overrides[k] = v;
  const profile = defaultProfile(ctx, overrides as Partial<AthleteProfile>);
  const fitness = derive({ ...rider, state: { ...rider.state, profile } }).today?.fitness ?? 0;
  const next = completeOnboarding(ctx, profile, fitness);
  const fields = [
    fieldWrite(env, userId, "onboarded", true, nowMs),
    fieldWrite(env, userId, "timeZone", timeZone, nowMs),
    ...(body.trainingArea ? [fieldWrite(env, userId, "trainingArea", coarseArea(body.trainingArea), nowMs)] : []),
    ...Object.entries(next.profile)
      .filter(([k]) => PROFILE_KEYS.has(k) && k !== "checkIns" && k !== "soreness" && k !== "health")
      .map(([k, v]) => fieldWrite(env, userId, k, v, nowMs)),
    changeStatement(env, userId, "profile", "profile", nowMs),
  ];
  // Every field is written above, so the commit only adds the revision.
  const { changed } = await commit(env, { ...rider, state: { ...rider.state, profile: next.profile } }, next, "onboarding", nowMs, fields);
  return { plan: await planAt(env, userId, { ctx, state: next }), changed, messages: [] };
}

/** The morning check-in; a tired one replans when this week holds a harder-nudged session to pause. */
async function checkin(env: Env, userId: string, body: Checkin, nowMs: number): Promise<ReplanAnswer> {
  await env.DB.batch([
    env.DB.prepare(
      `INSERT INTO checkins (user_id, day, answers, updated_at) VALUES (?, ?, ?, ?)
       ON CONFLICT(user_id, day) DO UPDATE SET answers = excluded.answers, updated_at = excluded.updated_at`,
    ).bind(userId, body.date, JSON.stringify(body.answers), nowMs),
    changeStatement(env, userId, "checkin", body.date, nowMs),
  ]);
  const rider = await loadRider(env, userId, nowMs);
  const feeling = body.answers.feeling as Feeling | undefined;
  if (!rider.state.onboarded || feeling === undefined || body.date !== rider.ctx.cal.day(rider.ctx.now)) {
    return { changed: [], messages: [], plan: await planAt(env, userId, rider) };
  }
  const d = derive(rider);
  const { state, changes } = recordCheckIn(rider.ctx, rider.state, feeling, replanInputs(rider, d));
  const { changed } = await commit(env, rider, state, "checkin", nowMs);
  return { changed, messages: changes.map((c) => c.message), plan: await planAt(env, userId, { ctx: rider.ctx, state }) };
}

const byStart = (a: Activity, b: Activity) => (a.startDate < b.startDate ? -1 : a.startDate > b.startDate ? 1 : 0);

/** The same ride from another service: same sport, starts within three minutes, lasts within five. */
function sameRide(a: Activity, b: Activity): boolean {
  return (
    a.source !== b.source &&
    a.sport === b.sport &&
    Math.abs(toMs(a.startDate) - toMs(b.startDate)) < 180_000 &&
    Math.abs(a.durationSec - b.durationSec) < 300
  );
}

/** At most this many points of a GPS track are kept, enough to draw its map. */
export const TRACK_POINTS = 400;

/** Every nth point of the track, its last kept, rounded to about a metre. */
export function thinTrack(latlng: number[][]): number[][] {
  const points = latlng.filter((p) => Array.isArray(p) && p.length === 2 && Number.isFinite(p[0]) && Number.isFinite(p[1]));
  if (points.length < 2) return [];
  const step = Math.ceil(points.length / TRACK_POINTS);
  const out = points.filter((_, k) => k % step === 0);
  if (out.at(-1) !== points.at(-1)) out.push(points.at(-1)!);
  return out.map(([lat, lon]) => [Math.round(lat! * 1e5) / 1e5, Math.round(lon! * 1e5) / 1e5]);
}

const round = (values: unknown, places: number) =>
  Array.isArray(values) ? values.map((v) => (typeof v === "number" ? Math.round(v * 10 ** places) / 10 ** places : v)) : values;

/**
 * The per-second channels kept with the summary: enough to score, zone and chart it, with the GPS track thinned for a
 * map; the FIT in R2 keeps the rest.
 */
function stored(a: Activity): Activity {
  if (!a.streams) return a;
  const { latlng, distance, altitude, ...streams } = a.streams as unknown as Record<string, unknown>;
  const kept: Record<string, unknown> = { ...streams };
  if (Array.isArray(distance)) kept.distance = round(distance, 0);
  if (Array.isArray(altitude)) kept.altitude = round(altitude, 1);
  const track = Array.isArray(latlng) ? thinTrack(latlng as number[][]) : [];
  return { ...a, streams: kept as unknown as Activity["streams"], ...(track.length > 1 ? { track } : {}) };
}

/**
 * Adds rides to the history: scored afresh from their streams and judged against the plan (a device's own figures and
 * verdicts are discarded, engine/src/ride/judge.ts), replacing the same id, and of two copies of one ride from different services keeping the one with
 * streams or power. Deleted ids stay deleted.
 */
function merge(rider: Rider, incoming: Activity[], tombstones: Set<string>, ftp: number, purchases: readonly Purchase[]) {
  let activities = [...rider.activities];
  const writes: Activity[] = [];
  const removed: string[] = [];
  let added = 0;
  const sessions = rider.state.plan.weeks.flatMap((w) => w.sessions);
  const sessionOf = (a: Activity): PlannedSession | undefined =>
    a.plannedSessionID !== undefined ? sessions.find((s) => s.id === a.plannedSessionID) : sessions.find((s) => s.activityID === a.id);
  for (const raw of incoming) {
    if (tombstones.has(raw.id)) continue;
    // Providers send null for what they don't know; the engine's records leave it out.
    const fresh = Object.fromEntries(Object.entries(raw).filter(([, v]) => v !== null)) as unknown as Activity;
    fresh.laps ??= [];
    fresh.startDate = fromMs(Math.floor(toMs(raw.startDate) / 1000) * 1000);
    if (fresh.streams?.power?.length) {
      delete fresh.normalizedPower;
      delete fresh.avgPower;
      delete fresh.meanMax;
    }
    delete fresh.tss;
    const judged = judgeRide(rider.ctx, keepOwnedBike(fresh, purchases), { session: sessionOf(fresh), ftp, stored: activities.find((a) => a.id === fresh.id) });
    const scored = stored(scoreActivity(rider.ctx, judged, ftp, rider.state.profile).activity);
    const same = activities.findIndex((a) => a.id === scored.id);
    if (same >= 0) {
      activities[same] = scored;
      writes.push(scored);
      continue;
    }
    const dup = activities.findIndex((a) => sameRide(a, scored));
    if (dup >= 0) {
      const old = activities[dup];
      if ((scored.streams && !old.streams) || (hasPower(scored) && !hasPower(old))) {
        removed.push(old.id);
        activities[dup] = scored;
        writes.push(scored);
      }
      continue;
    }
    activities.push(scored);
    writes.push(scored);
    added += 1;
  }
  activities = activities.sort(byStart);
  return { activities, writes, removed, added };
}

async function tombstones(env: Env, userId: string): Promise<Set<string>> {
  const { results } = await env.DB.prepare("SELECT id FROM activities WHERE user_id = ? AND deleted = 1").bind(userId).all<{ id: string }>();
  return new Set(results.map((r) => r.id));
}

function activityWrite(env: Env, userId: string, a: Activity, nowMs: number): D1PreparedStatement {
  return env.DB.prepare(
    `INSERT INTO activities (user_id, id, started_at, source, summary, updated_at, deleted) VALUES (?, ?, ?, ?, ?, ?, 0)
     ON CONFLICT(user_id, id) DO UPDATE SET started_at = excluded.started_at, source = excluded.source,
       summary = excluded.summary, updated_at = excluded.updated_at, deleted = 0`,
  ).bind(userId, a.id, a.startDate, a.source, JSON.stringify(a), nowMs);
}

/** A deleted activity keeps a row without a summary, so a provider's next pull doesn't bring it back. */
function tombstoneWrite(env: Env, userId: string, id: string, nowMs: number): D1PreparedStatement {
  return env.DB.prepare(
    `INSERT INTO activities (user_id, id, summary, updated_at, deleted) VALUES (?, ?, NULL, ?, 1)
     ON CONFLICT(user_id, id) DO UPDATE SET summary = NULL, updated_at = excluded.updated_at, deleted = 1`,
  ).bind(userId, id, nowMs);
}

/** New rides replan the week and move "Train my limiter" with the rider profile, as the apps' store did. */
function replanWith(rider: Rider, activities: Activity[]): { state: TrainingState; messages: string[] } {
  const withRides: Rider = { ...rider, activities };
  if (!rider.state.onboarded) return { state: rider.state, messages: [] };
  const d = derive(withRides);
  const refreshed = refreshPlan(rider.ctx, rider.state, replanInputs(withRides, d));
  let state = refreshed.state;
  if (state.profile.trainsLimiter === true) {
    const focus = limiterFocus({ ...withRides, state }, d);
    if (focus !== state.profile.limiterFocus) {
      state = updateProfile(rider.ctx, state, (p) => {
        const { limiterFocus: _, ...rest } = p;
        return (focus ? { ...rest, limiterFocus: focus } : rest) as AthleteProfile;
      }, d.today?.fitness ?? 0);
    }
  }
  return { state, messages: refreshed.changes.map((c) => c.message) };
}

/**
 * Stores rides and replans around them. A ride from a device answers with the server's verdict and what it earned, and a
 * ride that earns a level or a badge sends the rider's phones a notification, so they hear of it with Zephyr closed
 * (spec/composites/achievements.md).
 */
async function addRides(
  env: Env,
  userId: string,
  incoming: Activity[],
  reason: string,
  nowMs: number,
  judged = false,
): Promise<ReplanAnswer> {
  const [rider, purchases] = await Promise.all([loadRider(env, userId, nowMs), loadPurchases(env, userId)]);
  const d = derive(rider);
  const merged = merge(rider, incoming, await tombstones(env, userId), d.ftp, purchases);
  const { removed, added } = merged;
  if (merged.writes.length === 0) return { changed: [], messages: [], plan: await planAt(env, userId, rider), added: 0 };
  // The judged efforts' traces go to the rider's segment bests; the rides are stored without them.
  const bests = segmentBestWrites(env, userId, riderName(rider.state.profile.name), merged.writes, nowMs);
  const writes = merged.writes.map(withoutTraces);
  const activities = merged.activities.map(withoutTraces);
  const extra = [
    ...bests,
    ...removed.map((id) => tombstoneWrite(env, userId, id, nowMs)),
    ...writes.map((a) => activityWrite(env, userId, a, nowMs)),
    ...writes.map((a) => changeStatement(env, userId, "activity", a.id, nowMs)),
  ];
  const { state, messages } = replanWith(rider, activities);
  const { changed } = await commit(env, rider, state, reason, nowMs, extra);
  const last = writes.at(-1);
  const ride = [...writes].sort(byStart).at(-1);
  const moment = ride && (judged || env.APNS_AUTH_KEY) ? rideMoment(rider, activities, state, ride, purchases, nowMs) : undefined;
  if (moment && ride) await announce(env, rider, ride, moment);
  const answer: ReplanAnswer = { changed, messages, plan: await planAt(env, userId, { ctx: rider.ctx, state }), added, ...(last ? { activity: last } : {}) };
  if (judged && last) {
    answer.review = sessionReview({ ...rider, state, activities }, last);
    if (moment) answer.progress = moment;
  }
  return answer;
}

/** What the newest ride earned: its XP, a level and its unlocks, badges and achievements, all worked out here. */
function rideMoment(rider: Rider, activities: Activity[], state: TrainingState, ride: Activity, purchases: readonly Purchase[], nowMs: number): ProgressMoment {
  const before = computeProgression(rider.ctx, rider.activities, rider.state.plan, rider.ctx.now);
  const after = computeProgression(rider.ctx, activities, state.plan, rider.ctx.now);
  const garage = equipmentMoment(garageShop(rider.activities, purchases, nowMs), garageShop(activities, purchases, nowMs), ride);
  return { ...progressMoment(after, before, ride.id), ...garage };
}

/** A level or badge from the newest of the rides, as the Mac's toast says it. Push isn't configured: nothing to send. */
async function announce(env: Env, rider: Rider, ride: Activity, moment: ProgressMoment) {
  if (ride.sport === "strength" || !env.APNS_AUTH_KEY || !isNotableMoment(moment)) return;
  const earned = [...moment.routeBadges, ...moment.achievements].map((e) => e.title);
  const title = moment.level.number > moment.previousLevel ? `Level ${moment.level.number}` : earned[0] ?? "New badge";
  const body = [ride.name, ...earned.filter((t) => t !== title)].join(" · ");
  try {
    await notifyRider(env, rider.userId, title, body);
  } catch (err) {
    console.warn("progress notification", err);
  }
}

/** A strength log becomes an activity scored by its session RPE, and the week replans around it. */
async function strength(env: Env, userId: string, id: string, body: StrengthUpload, nowMs: number): Promise<ReplanAnswer> {
  const rider = await loadRider(env, userId, nowMs);
  const { ctx } = rider;
  const performedAt = fromMs(toMs(body.log.performedAt));
  const log = { ...body.log, id, performedAt, updatedAt: ctx.now };
  const template = ctx.lib.strengthSession(log.templateID);
  if (!template) throw new HttpError("bad_request");
  const raw: Activity = {
    id: `strength-${id}`,
    source: "zephyr",
    name: template.name,
    sport: "strength",
    startDate: performedAt,
    durationSec: log.durationMinutes * 60,
    laps: [],
    strength: log,
    ...(body.sessionId ? { plannedSessionID: body.sessionId } : {}),
  };
  return addRides(env, userId, [raw], "strength", nowMs);
}

/** The rider's effort: a strength session's sets its load, a ride's calibrates RPE to TSS once there are enough. */
async function rate(env: Env, userId: string, id: string, rpe: number, nowMs: number): Promise<ReplanAnswer> {
  const rider = await loadRider(env, userId, nowMs);
  const index = rider.activities.findIndex((a) => a.id === id);
  if (index < 0) throw new HttpError("not_found");
  const activities = [...rider.activities];
  const rated: Activity = { ...activities[index] };
  if (rated.strength) rated.strength = { ...rated.strength, sessionRPE: rpe, updatedAt: rider.ctx.now };
  else rated.sessionRPE = rpe;
  activities[index] = rated;
  const calibration = fitRPECalibration(activities);
  const profile = { ...rider.state.profile };
  if (calibration) profile.rpeCalibration = calibration;
  else delete profile.rpeCalibration;
  const d = derive(rider);
  const rescored = activities.map((a) => (a.strength ? scoreActivity(rider.ctx, a, d.ftp, profile).activity : a));
  const writes = rescored.filter((a, i) => a.strength || i === index);
  const calibrated: Rider = { ...rider, state: { ...rider.state, profile } };
  const { state, messages } = replanWith(calibrated, rescored);
  const extra = [
    ...writes.map((a) => activityWrite(env, userId, a, nowMs)),
    changeStatement(env, userId, "activity", id, nowMs),
  ];
  const { changed } = await commit(env, rider, state, "rating", nowMs, extra);
  return { changed, messages, plan: await planAt(env, userId, { ctx: rider.ctx, state }), activity: rescored[index] };
}

/** Gone from the history for good, and the week replans without it. */
async function deleteActivity(env: Env, userId: string, id: string, nowMs: number): Promise<ReplanAnswer> {
  const rider = await loadRider(env, userId, nowMs);
  const activities = rider.activities.filter((a) => a.id !== id);
  const extra = [tombstoneWrite(env, userId, id, nowMs), changeStatement(env, userId, "activity", id, nowMs)];
  const { state, messages } = activities.length === rider.activities.length ? { state: rider.state, messages: [] } : replanWith(rider, activities);
  const { changed } = await commit(env, rider, state, "delete activity", nowMs, extra);
  return { changed, messages, plan: await planAt(env, userId, { ctx: rider.ctx, state }) };
}

/** A ride's FIT arrived after its record: its numbers are recomputed from the file. No ride yet: its upload will read it. */
async function refit(env: Env, userId: string, id: string, nowMs: number): Promise<ReplanAnswer> {
  const rider = await loadRider(env, userId, nowMs);
  const existing = rider.activities.find((a) => a.id === id);
  if (!existing) return { changed: [], messages: [], plan: await planAt(env, userId, rider), added: 0 };
  return addRides(env, userId, [await withStoredFIT(env, userId, existing)], "ride", nowMs, true);
}

/** A saved custom workout's swaps take its new load; a deleted one's go back to the plan's. */
async function customWorkoutChanged(env: Env, userId: string, id: string, deleted: boolean, nowMs: number): Promise<ReplanAnswer> {
  const rider = await loadRider(env, userId, nowMs);
  const template = rider.ctx.lib.template(id);
  const plan = deleted ? dropCustomSwaps(rider.ctx, rider.state.plan, id) : template ? rescoreCustomSwaps(rider.state.plan, template) : rider.state.plan;
  const next = { ...rider.state, plan };
  const { changed } = await commit(env, rider, next, deleted ? "custom workout deleted" : "custom workout", nowMs);
  return { changed, messages: [], plan: await planAt(env, userId, { ctx: rider.ctx, state: next }) };
}

export async function runAction(env: Env, userId: string, action: LockAction, nowMs: number): Promise<ReplanAnswer> {
  switch (action.kind) {
    case "onboarding":
      return onboard(env, userId, action.body, nowMs);
    case "checkin":
      return checkin(env, userId, action.body, nowMs);
    case "strength":
      return strength(env, userId, action.id, action.body, nowMs);
    case "activity":
      return addRides(env, userId, [await withStoredFIT(env, userId, action.body.activity as unknown as Activity)], "ride", nowMs, true);
    case "rate":
      return rate(env, userId, action.id, action.sessionRPE, nowMs);
    case "deleteActivity":
      return deleteActivity(env, userId, action.id, nowMs);
    case "import":
      return addRides(env, userId, action.activities, "import", nowMs);
    case "fit":
      return refit(env, userId, action.id, nowMs);
    case "customWorkout":
      return customWorkoutChanged(env, userId, action.id, action.deleted, nowMs);
  }
}
