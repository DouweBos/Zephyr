import { type ActivityDetail, ActivityRating, ActivityUpload, Checkin, Day, HealthDays, Onboarding, PlanOpRequest, type Profile, ProfileField, StrengthUpload, TrainingArea } from "@zephyr/api";
import { z } from "zod";
import type { Ctx } from "../context";
import { HttpError, json, readJson } from "../http";
import { sendToRiderLock } from "../riderLock";
import { type Activity, thresholdHeartRate, timeInHeartRateZonesOfStream, timeInZonesOfStream } from "@zephyr/engine";
import { sessionReview } from "./review";
import { coarseArea, derive, loadRider } from "./state";
import { planAt } from "./ops";
import { changeStatement, latestRevision } from "./store";

const ProfilePatch = z.object({ fields: z.record(z.string().min(1).max(64), ProfileField) });

async function body<T>(ctx: Ctx, schema: z.ZodType<T>): Promise<T> {
  const parsed = schema.safeParse(await readJson(ctx.request));
  if (!parsed.success) throw new HttpError("bad_request");
  return parsed.data;
}

export async function getProfile(ctx: Ctx): Promise<Response> {
  const { results } = await ctx.env.DB.prepare("SELECT field, value, updated_at FROM profile_fields WHERE user_id = ?")
    .bind(ctx.userId)
    .all<{ field: string; value: string; updated_at: number }>();
  const fields: Profile["fields"] = {};
  for (const r of results) fields[r.field] = { value: JSON.parse(r.value), updatedAt: r.updated_at };
  // The whole engine profile too (defaults, check-ins and health filled in), as the apps cache it.
  const rider = await loadRider(ctx.env, ctx.userId, ctx.now);
  return json({ fields, profile: rider.state.profile, onboarded: rider.state.onboarded } satisfies Profile);
}

/** The training area is kept only to about 11 km, whatever a client sends: an area, never the rider's door. */
function coarseField(value: unknown): unknown {
  if (value === null || value === undefined) return null;
  const area = TrainingArea.safeParse(value);
  if (!area.success) throw new HttpError("bad_request");
  return coarseArea(area.data);
}

/** Field-level last write wins: a field older than the stored one is ignored. */
export async function patchProfile(ctx: Ctx): Promise<Response> {
  const entries = Object.entries((await body(ctx, ProfilePatch)).fields).map(([field, f]) =>
    field === "trainingArea" ? ([field, { ...f, value: coarseField(f.value) }] as const) : ([field, f] as const),
  );
  if (entries.length === 0) throw new HttpError("bad_request");
  const writes = entries.map(([field, { value, updatedAt }]) =>
    ctx.env.DB.prepare(
      `INSERT INTO profile_fields (user_id, field, value, updated_at) VALUES (?, ?, ?, ?)
       ON CONFLICT(user_id, field) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at
       WHERE excluded.updated_at > profile_fields.updated_at`,
    ).bind(ctx.userId, field, JSON.stringify(value ?? null), updatedAt),
  );
  await ctx.env.DB.batch([...writes, changeStatement(ctx.env, ctx.userId, "profile", "profile", ctx.now)]);
  return getProfile(ctx);
}

export async function getPlan(ctx: Ctx): Promise<Response> {
  const from = Day.safeParse(ctx.url.searchParams.get("from") ?? "0000-01-01");
  const to = Day.safeParse(ctx.url.searchParams.get("to") ?? "9999-12-31");
  if (!from.success || !to.success) throw new HttpError("bad_request");
  const [latest, edited] = await Promise.all([
    latestRevision(ctx.env, ctx.userId),
    ctx.env.DB.prepare("SELECT MAX(updated_at) AS at FROM profile_fields WHERE user_id = ?").bind(ctx.userId).first<{ at: number | null }>(),
  ]);
  // Session actions move with the day and the profile (a trainer), not only the revision; the hour covers the day.
  const day = new Date(ctx.now).toISOString().slice(0, 13);
  const tag = `"rev-${latest.revision}-${edited?.at ?? 0}-${day}-${from.data}-${to.data}"`;
  if (ctx.request.headers.get("if-none-match") === tag) return new Response(null, { status: 304, headers: { etag: tag } });
  const res = json(await planAt(ctx.env, ctx.userId, await loadRider(ctx.env, ctx.userId, ctx.now), from.data, to.data));
  res.headers.set("etag", tag);
  return res;
}

export async function postPlanOps(ctx: Ctx): Promise<Response> {
  return sendToRiderLock(ctx.env, ctx.userId, await body(ctx, PlanOpRequest));
}

/** Today's check-in may replan, so it goes through the rider's lock. */
export async function postCheckin(ctx: Ctx): Promise<Response> {
  return sendToRiderLock(ctx.env, ctx.userId, { kind: "checkin", body: await body(ctx, Checkin) }, "action");
}

/** Builds the first plan (or a fresh one) from the rider's answers. */
export async function postOnboarding(ctx: Ctx): Promise<Response> {
  return sendToRiderLock(ctx.env, ctx.userId, { kind: "onboarding", body: await body(ctx, Onboarding) }, "action");
}

/** A logged strength session, under the client's id for the log. */
export async function putStrength(ctx: Ctx): Promise<Response> {
  const id = ctx.params[0];
  if (!/^[A-Za-z0-9-]{1,100}$/.test(id)) throw new HttpError("bad_request");
  return sendToRiderLock(ctx.env, ctx.userId, { kind: "strength", id, body: await body(ctx, StrengthUpload) }, "action");
}

/** Daily summaries only: a body with anything beyond the summary fields is refused. */
export async function putHealthDays(ctx: Ctx): Promise<Response> {
  const { days } = await body(ctx, HealthDays);
  if (days.length === 0) return json({ accepted: 0 });
  const writes = days.map((d) =>
    ctx.env.DB.prepare(
      `INSERT INTO health_days (user_id, day, hrv_ms, resting_hr, sleep_s, updated_at) VALUES (?, ?, ?, ?, ?, ?)
       ON CONFLICT(user_id, day) DO UPDATE SET hrv_ms = excluded.hrv_ms, resting_hr = excluded.resting_hr,
         sleep_s = excluded.sleep_s, updated_at = excluded.updated_at`,
    ).bind(ctx.userId, d.date, d.hrvMs, d.restingHr, d.sleepS, ctx.now),
  );
  await ctx.env.DB.batch([...writes, changeStatement(ctx.env, ctx.userId, "health", "days", ctx.now)]);
  return json({ accepted: days.length });
}

/** Health turned off: every summary the rider sent goes, and readiness stops reading them. */
export async function deleteHealthDays(ctx: Ctx): Promise<Response> {
  await ctx.env.DB.batch([
    ctx.env.DB.prepare("DELETE FROM health_days WHERE user_id = ?").bind(ctx.userId),
    changeStatement(ctx.env, ctx.userId, "health", "days", ctx.now),
  ]);
  return json({ ok: true });
}

const CHANGES_PAGE = 500;

/** What changed after `since`; without it, only the latest cursor, so a client that just loaded everything starts there. */
export async function getChanges(ctx: Ctx): Promise<Response> {
  const raw = ctx.url.searchParams.get("since");
  if (raw === null) {
    const latest = await ctx.env.DB.prepare("SELECT MAX(seq) AS seq FROM changes WHERE user_id = ?")
      .bind(ctx.userId)
      .first<{ seq: number | null }>();
    return json({ changes: [], cursor: latest?.seq ?? 0 });
  }
  const since = Number(raw);
  if (!Number.isInteger(since) || since < 0) throw new HttpError("bad_request");
  const { results } = await ctx.env.DB.prepare(
    "SELECT seq, kind, id, at FROM changes WHERE user_id = ? AND seq > ? ORDER BY seq LIMIT ?",
  )
    .bind(ctx.userId, since, CHANGES_PAGE)
    .all<{ seq: number; kind: string; id: string; at: number }>();
  return json({ changes: results, cursor: results.at(-1)?.seq ?? since });
}

const ACTIVITY_ID = /^[A-Za-z0-9._:-]{1,128}$/;

function activityId(ctx: Ctx): string {
  const id = decodeURIComponent(ctx.params[0]);
  if (!ACTIVITY_ID.test(id)) throw new HttpError("bad_request");
  return id;
}

/** The history without per-second streams or tracks, newest first; deleted ones are left out. */
export async function listActivities(ctx: Ctx): Promise<Response> {
  const { results } = await ctx.env.DB.prepare(
    "SELECT summary FROM activities WHERE user_id = ? AND summary IS NOT NULL ORDER BY started_at DESC LIMIT 500",
  )
    .bind(ctx.userId)
    .all<{ summary: string }>();
  return json({
    activities: results.map((r) => {
      const { streams: _, track: _t, ...brief } = JSON.parse(r.summary) as Record<string, unknown>;
      return brief;
    }),
  });
}

/** One activity with the streams kept for it, and how its planned session went when it rode one. */
export async function getActivity(ctx: Ctx): Promise<Response> {
  const row = await ctx.env.DB.prepare("SELECT summary FROM activities WHERE user_id = ? AND id = ? AND summary IS NOT NULL")
    .bind(ctx.userId, activityId(ctx))
    .first<{ summary: string }>();
  if (!row) throw new HttpError("not_found");
  const activity = JSON.parse(row.summary) as Activity;
  const rider = await loadRider(ctx.env, ctx.userId, ctx.now);
  const review = sessionReview(rider, activity);
  const zones = {
    power: timeInZonesOfStream(activity.streams?.power ?? [], derive(rider).ftp),
    heartRate: timeInHeartRateZonesOfStream(activity.streams?.heartRate ?? [], thresholdHeartRate(rider.state.profile)),
  };
  return json({ ...activity, review, zones } satisfies ActivityDetail);
}

const MAX_ACTIVITY_BYTES = 8 * 1024 * 1024;

/** A ride recorded on a device, scored again here and replanned around. */
export async function putActivity(ctx: Ctx): Promise<Response> {
  const id = activityId(ctx);
  const parsed = ActivityUpload.safeParse(await readJson(ctx.request, MAX_ACTIVITY_BYTES));
  if (!parsed.success || parsed.data.activity.id !== id) throw new HttpError("bad_request");
  return sendToRiderLock(ctx.env, ctx.userId, { kind: "activity", body: parsed.data }, "action");
}

export async function rateActivity(ctx: Ctx): Promise<Response> {
  const id = activityId(ctx);
  const { sessionRPE } = await body(ctx, ActivityRating);
  return sendToRiderLock(ctx.env, ctx.userId, { kind: "rate", id, sessionRPE }, "action");
}

export async function deleteActivity(ctx: Ctx): Promise<Response> {
  return sendToRiderLock(ctx.env, ctx.userId, { kind: "deleteActivity", id: activityId(ctx) }, "action");
}
