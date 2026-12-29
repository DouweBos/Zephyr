import { Checkin, Day, HealthDays, Onboarding, PlanOpRequest, type Profile, ProfileField, StrengthUpload } from "@zephyr/api";
import { z } from "zod";
import type { Ctx } from "../context";
import { HttpError, json, readJson } from "../http";
import { sendToRiderLock } from "../riderLock";
import { changeStatement, latestRevision, sessionsBetween, weeksBetween } from "./store";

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
  const profile: Profile = { fields: {} };
  for (const r of results) profile.fields[r.field] = { value: JSON.parse(r.value), updatedAt: r.updated_at };
  return json(profile);
}

/** Field-level last write wins: a field older than the stored one is ignored. */
export async function patchProfile(ctx: Ctx): Promise<Response> {
  const entries = Object.entries((await body(ctx, ProfilePatch)).fields);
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
  const latest = await latestRevision(ctx.env, ctx.userId);
  const tag = `"rev-${latest.revision}-${from.data}-${to.data}"`;
  if (ctx.request.headers.get("if-none-match") === tag) return new Response(null, { status: 304, headers: { etag: tag } });
  const [weeks, sessions] = await Promise.all([
    weeksBetween(ctx.env, ctx.userId, from.data, to.data),
    sessionsBetween(ctx.env, ctx.userId, from.data, to.data),
  ]);
  const res = json({ ...latest, weeks, sessions });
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

const CHANGES_PAGE = 500;

export async function getChanges(ctx: Ctx): Promise<Response> {
  const since = Number(ctx.url.searchParams.get("since") ?? "0");
  if (!Number.isInteger(since) || since < 0) throw new HttpError("bad_request");
  const { results } = await ctx.env.DB.prepare(
    "SELECT seq, kind, id, at FROM changes WHERE user_id = ? AND seq > ? ORDER BY seq LIMIT ?",
  )
    .bind(ctx.userId, since, CHANGES_PAGE)
    .all<{ seq: number; kind: string; id: string; at: number }>();
  return json({ changes: results, cursor: results.at(-1)?.seq ?? since });
}

interface ActivityRow {
  id: string;
  started_at: string | null;
  source: string | null;
  summary: string | null;
}

const activity = (r: ActivityRow) => ({
  id: r.id,
  startedAt: r.started_at,
  source: r.source,
  summary: r.summary ? JSON.parse(r.summary) : null,
});

export async function listActivities(ctx: Ctx): Promise<Response> {
  const { results } = await ctx.env.DB.prepare(
    "SELECT id, started_at, source, summary FROM activities WHERE user_id = ? ORDER BY started_at DESC LIMIT 200",
  )
    .bind(ctx.userId)
    .all<ActivityRow>();
  return json({ activities: results.map(activity) });
}

export async function getActivity(ctx: Ctx): Promise<Response> {
  const row = await ctx.env.DB.prepare("SELECT id, started_at, source, summary FROM activities WHERE user_id = ? AND id = ?")
    .bind(ctx.userId, ctx.params[0])
    .first<ActivityRow>();
  if (!row) throw new HttpError("not_found");
  return json(activity(row));
}

export async function deleteActivity(ctx: Ctx): Promise<Response> {
  await ctx.env.DB.batch([
    ctx.env.DB.prepare("DELETE FROM activities WHERE user_id = ? AND id = ?").bind(ctx.userId, ctx.params[0]),
    changeStatement(ctx.env, ctx.userId, "activity", ctx.params[0], ctx.now),
  ]);
  return json({ ok: true });
}
