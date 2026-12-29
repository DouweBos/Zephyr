// Writes besides plan ops that replan, each run inside the rider's lock: onboarding, a check-in, a strength log.
import type { Checkin, Onboarding, StrengthUpload } from "@zephyr/api";
import {
  type Activity,
  type AthleteProfile,
  completeOnboarding,
  defaultProfile,
  type Feeling,
  fromMs,
  recordCheckIn,
  refreshPlan,
  scoreActivity,
  toMs,
} from "@zephyr/engine";
import type { Env } from "../env";
import { HttpError } from "../http";
import { commit, planAt } from "./ops";
import { derive, engineContext, fieldWrite, loadRider, PROFILE_KEYS, replanInputs, type Rider, validZone } from "./state";
import { changeStatement } from "./store";

export type LockAction =
  | { kind: "onboarding"; body: Onboarding }
  | { kind: "checkin"; body: Checkin }
  | { kind: "strength"; id: string; body: StrengthUpload };

/** Onboarding's first plan, from the rider's answers over the defaults, anchored on this week in their time zone. */
async function onboard(env: Env, userId: string, body: Onboarding, nowMs: number) {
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
    ...(body.trainingArea ? [fieldWrite(env, userId, "trainingArea", body.trainingArea, nowMs)] : []),
    ...Object.entries(next.profile)
      .filter(([k]) => PROFILE_KEYS.has(k) && k !== "checkIns" && k !== "soreness" && k !== "health")
      .map(([k, v]) => fieldWrite(env, userId, k, v, nowMs)),
    changeStatement(env, userId, "profile", "profile", nowMs),
  ];
  // Every field is written above, so the commit only adds the revision.
  const { changed } = await commit(env, { ...rider, state: { ...rider.state, profile: next.profile } }, next, "onboarding", nowMs, fields);
  return { plan: await planAt(env, userId), changed };
}

/** The morning check-in; a tired one replans when this week holds a harder-nudged session to pause. */
async function checkin(env: Env, userId: string, body: Checkin, nowMs: number) {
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
    return { ok: true, changed: [] as string[] };
  }
  const d = derive(rider);
  const { state } = recordCheckIn(rider.ctx, rider.state, feeling, replanInputs(rider, d));
  const { changed } = await commit(env, rider, state, "checkin", nowMs);
  return { ok: true, changed };
}

/** A strength log becomes an activity scored by its session RPE, and the week replans around it. */
async function strength(env: Env, userId: string, id: string, body: StrengthUpload, nowMs: number) {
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
  const d = derive(rider);
  const activity = scoreActivity(ctx, raw, d.ftp, rider.state.profile).activity;
  const write = env.DB.prepare(
    `INSERT INTO activities (user_id, id, started_at, source, summary, updated_at) VALUES (?, ?, ?, ?, ?, ?)
     ON CONFLICT(user_id, id) DO UPDATE SET started_at = excluded.started_at, source = excluded.source,
       summary = excluded.summary, updated_at = excluded.updated_at`,
  ).bind(userId, activity.id, activity.startDate, activity.source, JSON.stringify(activity), nowMs);
  const activities = [...rider.activities.filter((a) => a.id !== activity.id), activity].sort((a, b) =>
    a.startDate < b.startDate ? -1 : a.startDate > b.startDate ? 1 : 0,
  );
  const withRide: Rider = { ...rider, activities };
  const extra = [write, changeStatement(env, userId, "activity", activity.id, nowMs)];
  if (!rider.state.onboarded) {
    await env.DB.batch(extra);
    return { activity, changed: [] as string[] };
  }
  const { state } = refreshPlan(ctx, rider.state, replanInputs(withRide, derive(withRide)));
  const { changed } = await commit(env, rider, state, "strength", nowMs, extra);
  return { activity, changed };
}

export function runAction(env: Env, userId: string, action: LockAction, nowMs: number): Promise<unknown> {
  switch (action.kind) {
    case "onboarding":
      return onboard(env, userId, action.body, nowMs);
    case "checkin":
      return checkin(env, userId, action.body, nowMs);
    case "strength":
      return strength(env, userId, action.id, action.body, nowMs);
  }
}
