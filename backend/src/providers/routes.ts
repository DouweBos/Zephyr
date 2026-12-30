import { OAuthAuthorize, ProviderImport, type ProviderInfo } from "@zephyr/api";
import { type Activity, parsePlannedWorkouts } from "../activity";
import type { Ctx } from "../context";
import { appScheme, type Env, originOf } from "../env";
import { HttpError, isRecord, json, readJson, redirect } from "../http";
import { enforce, LIMITS } from "../ratelimit";
import { pkceChallenge, randomToken } from "./oauth";
import { type Provider, PROVIDERS, providerById } from "./provider";
import { ingestRides } from "./ingest";
import { disconnect, getTokens, linkFor, putTokens, saveLink, storedActivities, validToken } from "./tokens";

const STATE_TTL_S = 600;

interface OAuthState {
  userId: string;
  provider: string;
  verifier?: string;
  /** Where the callback lands: the web app at this origin's `/app/connections`, or the apps' scheme when absent. */
  returnTo?: string;
}

function provider(ctx: Ctx): Provider {
  const p = providerById(ctx.params[0]);
  if (!p) throw new HttpError("not_found");
  return p;
}

function isLocal(url: URL): boolean {
  return url.hostname === "localhost" || url.hostname === "127.0.0.1";
}

/** Localhost serves its own callback so `wrangler dev` round-trips work. */
function redirectUri(env: Env, url: URL, id: string): string {
  return `${isLocal(url) ? url.origin : originOf(env)}/api/oauth/${id}/callback`;
}

/** The web app's Connections on this Worker's own origin; no other origin is ever a return target. */
function webReturn(env: Env, url: URL): string {
  return `${isLocal(url) ? url.origin : originOf(env)}/app/connections`;
}

function appRedirect(env: Env, id: string, status: "connected" | "error", reason?: string, returnTo?: string): Response {
  const q = new URLSearchParams({ status });
  if (reason) q.set("reason", reason);
  if (returnTo) {
    q.set("provider", id);
    return redirect(`${returnTo}?${q}`);
  }
  return redirect(`${appScheme(env)}://connections/${id}?${q}`);
}

/** The optional `{client}` body: "web" returns to the web app, anything else (or none) to the apps. */
async function authorizeClient(request: Request): Promise<"web" | "app"> {
  if (!request.body) return "app";
  const raw = await request.text();
  if (!raw) return "app";
  let parsed: unknown;
  try {
    parsed = JSON.parse(raw);
  } catch {
    throw new HttpError("bad_request");
  }
  const body = OAuthAuthorize.safeParse(isRecord(parsed) ? parsed : {});
  if (!body.success) throw new HttpError("bad_request");
  return body.data.client ?? "app";
}

/** `configured` is false until the provider's OAuth app is registered, so clients show it as unavailable, not broken. */
export function providerConfig(env: Env): ProviderInfo[] {
  return PROVIDERS.map((p) => ({ id: p.id, name: p.name, capabilities: p.capabilities, configured: p.configured(env) }));
}

export async function listProviders(ctx: Ctx): Promise<Response> {
  const out = await Promise.all(
    PROVIDERS.map(async (p) => {
      const [token, link] = await Promise.all([getTokens(ctx.env, p.id, ctx.userId), linkFor(ctx.env, p.id, ctx.userId)]);
      const connected = Boolean(token && link);
      return {
        id: p.id,
        connected,
        athleteName: connected ? (token?.athleteName ?? null) : null,
        connectedAt: connected ? (link?.connected_at ?? null) : null,
      };
    }),
  );
  return json(out);
}

export async function authorize(ctx: Ctx): Promise<Response> {
  const p = provider(ctx);
  await enforce(ctx.env.KV, "authorize", ctx.userId, LIMITS.authorize, ctx.now);
  if (!p.configured(ctx.env)) throw new HttpError("provider_error", `${p.id} not configured`);
  const client = await authorizeClient(ctx.request);
  const state = randomToken();
  const verifier = p.pkce ? randomToken(48) : undefined;
  const record: OAuthState = {
    userId: ctx.userId,
    provider: p.id,
    ...(verifier ? { verifier } : {}),
    ...(client === "web" ? { returnTo: webReturn(ctx.env, ctx.url) } : {}),
  };
  await ctx.env.KV.put(`oauth-state:${state}`, JSON.stringify(record), { expirationTtl: STATE_TTL_S });
  const challenge = verifier ? await pkceChallenge(verifier) : undefined;
  return json({ url: p.authorizeUrl(ctx.env, state, redirectUri(ctx.env, ctx.url, p.id), challenge) });
}

export async function callback(ctx: Ctx): Promise<Response> {
  const p = provider(ctx);
  const q = ctx.url.searchParams;
  const state = q.get("state");
  const stored = state ? await ctx.env.KV.get<OAuthState>(`oauth-state:${state}`, "json") : null;
  if (state && stored) await ctx.env.KV.delete(`oauth-state:${state}`);
  // A stored return is trusted only because authorize wrote it from this Worker's own origin.
  const returnTo = stored?.provider === p.id ? stored.returnTo : undefined;
  if (q.get("error")) return appRedirect(ctx.env, p.id, "error", q.get("error") === "access_denied" ? "access_denied" : "provider_error", returnTo);
  if (!stored || stored.provider !== p.id) return appRedirect(ctx.env, p.id, "error", "invalid_state");
  const code = q.get("code");
  if (!code) return appRedirect(ctx.env, p.id, "error", "bad_request", returnTo);
  try {
    const token = await p.exchange(ctx.env, code, redirectUri(ctx.env, ctx.url, p.id), stored.verifier);
    if (!token.athleteId) throw new HttpError("provider_error", "no athlete id");
    await ctx.env.DB.prepare("INSERT INTO users (id, created_at) VALUES (?, ?) ON CONFLICT(id) DO NOTHING")
      .bind(stored.userId, ctx.now)
      .run();
    await saveLink(ctx.env, p.id, token.athleteId, stored.userId, ctx.now);
    await putTokens(ctx.env, p.id, stored.userId, token);
  } catch (err) {
    console.error(`${p.id} oauth exchange`, err);
    return appRedirect(ctx.env, p.id, "error", "provider_error", returnTo);
  }
  return appRedirect(ctx.env, p.id, "connected", undefined, returnTo);
}

export async function disconnectProvider(ctx: Ctx): Promise<Response> {
  const p = provider(ctx);
  const token = await getTokens(ctx.env, p.id, ctx.userId);
  if (token && p.deauthorize) {
    try {
      await p.deauthorize(ctx.env, token);
    } catch (err) {
      // The user still wants out locally even when the provider call fails.
      console.warn(`${p.id} deauthorize`, err);
    }
  }
  await disconnect(ctx.env, p.id, ctx.userId);
  return json({ ok: true });
}

async function connectedToken(ctx: Ctx, p: Provider) {
  try {
    const token = await validToken(ctx.env, p, ctx.userId, ctx.now);
    if (!token) throw new HttpError("not_found");
    return token;
  } catch (err) {
    if (err instanceof HttpError) throw err;
    throw new HttpError("provider_error");
  }
}

/** A provider's rides since `after` (epoch seconds), newest first: a fresh pull merged with what webhooks stored. */
async function pullActivities(ctx: Ctx, p: Provider, after: number): Promise<Activity[]> {
  const token = await connectedToken(ctx, p);
  let pulled: Activity[] = [];
  if (p.fetchActivities) {
    try {
      pulled = await p.fetchActivities(ctx.env, token, after, ctx.userId);
    } catch (err) {
      if (err instanceof HttpError && err.code === "provider_error") throw err;
      throw new HttpError("provider_error", String(err));
    }
  }
  const merged = new Map<string, Activity>();
  for (const a of await storedActivities(ctx.env, ctx.userId, p.id)) merged.set(a.id, a);
  // A fresh pull wins unless it lacks the streams a webhook already delivered.
  for (const a of pulled) {
    const prev = merged.get(a.id);
    merged.set(a.id, prev?.streams && !a.streams ? { ...a, streams: prev.streams, laps: prev.laps } : a);
  }
  const afterMs = after * 1000;
  return [...merged.values()]
    .filter((a) => Date.parse(a.startDate) >= afterMs)
    .sort((a, b) => Date.parse(b.startDate) - Date.parse(a.startDate));
}

function afterParam(raw: unknown): number {
  const after = Number(raw ?? 0);
  if (!Number.isFinite(after) || after < 0) throw new HttpError("bad_request");
  return after;
}

export async function providerActivities(ctx: Ctx): Promise<Response> {
  const p = provider(ctx);
  return json({ activities: await pullActivities(ctx, p, afterParam(ctx.url.searchParams.get("after"))) });
}

/** `POST /api/providers/:id/import {after}`: the provider's rides into the history, replanned in the rider's lock. */
export async function importProviderRides(ctx: Ctx): Promise<Response> {
  const p = provider(ctx);
  const body = ProviderImport.safeParse(await readJson(ctx.request));
  if (!body.success) throw new HttpError("bad_request");
  const rides = await pullActivities(ctx, p, afterParam(body.data.after));
  // Oldest first, so the replan sees them in the order they were ridden.
  const res = await ingestRides(ctx.env, ctx.userId, rides.reverse());
  return res ?? json({ changed: [], messages: [], added: 0 });
}

export async function pushWorkouts(ctx: Ctx): Promise<Response> {
  const p = provider(ctx);
  const workouts = parsePlannedWorkouts(await readJson(ctx.request));
  if (!p.pushWorkouts) {
    return json({
      results: workouts.map((w) => ({ id: w.id, externalId: null, status: "unsupported", message: `${p.name} does not accept planned workouts` })),
    });
  }
  const token = await connectedToken(ctx, p);
  return json({ results: await p.pushWorkouts(ctx.env, token, workouts) });
}

const DAY = /^\d{4}-\d{2}-\d{2}$/;
/** A calendar sync covers at most this many days, so one call can't sweep a whole season. */
export const MAX_CALENDAR_DAYS = 31;

export async function syncCalendar(ctx: Ctx): Promise<Response> {
  const p = provider(ctx);
  if (!p.syncCalendar) throw new HttpError("not_found");
  const body = await readJson(ctx.request);
  const workouts = parsePlannedWorkouts(body);
  const { from, to } = body as { from?: unknown; to?: unknown };
  if (typeof from !== "string" || typeof to !== "string" || !DAY.test(from) || !DAY.test(to)) throw new HttpError("bad_request");
  const days = (Date.parse(to) - Date.parse(from)) / 86_400_000;
  if (!(days >= 0 && days <= MAX_CALENDAR_DAYS)) throw new HttpError("bad_request");
  if (workouts.some((w) => w.date < from || w.date > to)) throw new HttpError("bad_request");
  const token = await connectedToken(ctx, p);
  return json(await p.syncCalendar(ctx.env, token, { from, to }, workouts));
}

/** Marks a ride as taken by a provider, so a retry or a backfill never sends it there twice. */
const UPLOADED_TTL_S = 120 * 86_400;
function uploadedKey(provider: string, userId: string, activityId: string): string {
  return `ride-upload:${provider}:${userId}:${activityId}`;
}

/** One provider's try at one ride: "sent", "rejected" (refused for good), "already" or "failed" (worth a retry). */
async function uploadTo(ctx: Ctx, p: Provider, activityId: string, fit: ArrayBuffer): Promise<string | null> {
  if (!p.uploadRide) return null;
  if (await ctx.env.KV.get(uploadedKey(p.id, ctx.userId, activityId))) return "already";
  let token;
  try {
    token = await validToken(ctx.env, p, ctx.userId, ctx.now);
  } catch (err) {
    console.warn(`${p.id} token refresh`, err);
    return "failed";
  }
  if (!token) return null;
  try {
    const { permanent } = await p.uploadRide(ctx.env, token, activityId, fit);
    if (permanent) console.warn(`${p.id} refused ride ${activityId}`);
    await ctx.env.KV.put(uploadedKey(p.id, ctx.userId, activityId), permanent ? "rejected" : "sent", { expirationTtl: UPLOADED_TTL_S });
    return permanent ? "rejected" : "sent";
  } catch (err) {
    console.warn(`${p.id} ride upload`, err);
    return "failed";
  }
}

/**
 * Hands a stored FIT to every connected provider that takes finished rides. Throws (so the app keeps the file and
 * retries) only when a provider might take it later; one that already has it isn't sent it again on the retry.
 */
export async function forwardRide(ctx: Ctx, activityId: string, fit: ArrayBuffer): Promise<Record<string, string>> {
  const out: Record<string, string> = {};
  for (const p of PROVIDERS) {
    const result = await uploadTo(ctx, p, activityId, fit);
    if (result) out[p.id] = result === "already" ? "sent" : result;
  }
  if (Object.values(out).includes("failed")) throw new HttpError("provider_error", "ride upload failed");
  return out;
}

/** At most this many days and rides go up in one backfill. */
export const MAX_BACKFILL_DAYS = 90;
export const MAX_BACKFILL_RIDES = 120;

/** Uploads the rider's stored Zephyr rides from the last `days` to one provider, as offered once on connecting. */
export async function backfillRides(ctx: Ctx): Promise<Response> {
  const p = provider(ctx);
  if (!p.uploadRide) throw new HttpError("not_found");
  const body = (await readJson(ctx.request)) as { days?: unknown };
  const days = typeof body.days === "number" ? Math.floor(body.days) : NaN;
  if (!(days >= 1 && days <= MAX_BACKFILL_DAYS)) throw new HttpError("bad_request");
  await connectedToken(ctx, p);
  const since = new Date(ctx.now - days * 86_400_000).toISOString();
  const rows = await ctx.env.DB.prepare(
    "SELECT id, fit_key FROM activities WHERE user_id = ? AND summary IS NOT NULL AND fit_key IS NOT NULL AND started_at >= ? ORDER BY started_at LIMIT ?",
  )
    .bind(ctx.userId, since, MAX_BACKFILL_RIDES)
    .all<{ id: string; fit_key: string }>();
  const counts = { sent: 0, already: 0, rejected: 0, failed: 0 };
  for (const row of rows.results ?? []) {
    const object = await ctx.env.FIT.get(row.fit_key);
    if (!object) continue;
    const result = await uploadTo(ctx, p, row.id, await object.arrayBuffer());
    if (result && result in counts) counts[result as keyof typeof counts] += 1;
  }
  return json({ rides: (rows.results ?? []).length, ...counts });
}

export async function webhook(ctx: Ctx): Promise<Response> {
  const p = provider(ctx);
  if (!p.webhook) throw new HttpError("not_found");
  return p.webhook(ctx.request, ctx.env, ctx.waitUntil);
}
