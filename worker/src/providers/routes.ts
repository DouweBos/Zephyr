import { type Activity, parsePlannedWorkouts } from "../activity";
import type { Ctx } from "../context";
import { appScheme, type Env, originOf } from "../env";
import { HttpError, json, readJson, redirect } from "../http";
import { enforce, LIMITS } from "../ratelimit";
import { pkceChallenge, randomToken } from "./oauth";
import { type Provider, PROVIDERS, providerById } from "./provider";
import { disconnect, getTokens, linkFor, putTokens, saveLink, storedActivities, validToken } from "./tokens";

const STATE_TTL_S = 600;

interface OAuthState {
  userId: string;
  provider: string;
  verifier?: string;
}

function provider(ctx: Ctx): Provider {
  const p = providerById(ctx.params[0]);
  if (!p) throw new HttpError("not_found");
  return p;
}

/** Localhost serves its own callback so `wrangler dev` round-trips work. */
function redirectUri(env: Env, url: URL, id: string): string {
  const local = url.hostname === "localhost" || url.hostname === "127.0.0.1";
  return `${local ? url.origin : originOf(env)}/oauth/${id}/callback`;
}

function appRedirect(env: Env, id: string, status: "connected" | "error", reason?: string): Response {
  const q = new URLSearchParams({ status });
  if (reason) q.set("reason", reason);
  return redirect(`${appScheme(env)}://connections/${id}?${q}`);
}

export function providerConfig() {
  return PROVIDERS.map((p) => ({ id: p.id, name: p.name, capabilities: p.capabilities }));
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
  const state = randomToken();
  const verifier = p.pkce ? randomToken(48) : undefined;
  const record: OAuthState = { userId: ctx.userId, provider: p.id, ...(verifier ? { verifier } : {}) };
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
  if (q.get("error")) return appRedirect(ctx.env, p.id, "error", q.get("error") === "access_denied" ? "access_denied" : "provider_error");
  if (!stored || stored.provider !== p.id) return appRedirect(ctx.env, p.id, "error", "invalid_state");
  const code = q.get("code");
  if (!code) return appRedirect(ctx.env, p.id, "error", "bad_request");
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
    return appRedirect(ctx.env, p.id, "error", "provider_error");
  }
  return appRedirect(ctx.env, p.id, "connected");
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

export async function providerActivities(ctx: Ctx): Promise<Response> {
  const p = provider(ctx);
  const afterRaw = ctx.url.searchParams.get("after") ?? "0";
  const after = Number(afterRaw);
  if (!Number.isFinite(after) || after < 0) throw new HttpError("bad_request");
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
  const activities = [...merged.values()]
    .filter((a) => Date.parse(a.startDate) >= afterMs)
    .sort((a, b) => Date.parse(b.startDate) - Date.parse(a.startDate));
  return json({ activities });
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

/**
 * Hands a stored FIT to every connected provider that takes finished rides. Throws (so the app keeps the file and
 * retries) only when a provider might take it later; a refusal for good is logged and passed over.
 */
export async function forwardRide(ctx: Ctx, activityId: string, fit: ArrayBuffer): Promise<Record<string, string>> {
  const out: Record<string, string> = {};
  let retry = false;
  for (const p of PROVIDERS) {
    if (!p.uploadRide) continue;
    const token = await getTokens(ctx.env, p.id, ctx.userId);
    if (!token) continue;
    try {
      const { permanent } = await p.uploadRide(ctx.env, token, activityId, fit);
      if (permanent) console.warn(`${p.id} refused ride ${activityId}`);
      out[p.id] = permanent ? "rejected" : "sent";
    } catch (err) {
      console.warn(`${p.id} ride upload`, err);
      out[p.id] = "failed";
      retry = true;
    }
  }
  if (retry) throw new HttpError("provider_error", "ride upload failed");
  return out;
}

export async function webhook(ctx: Ctx): Promise<Response> {
  const p = provider(ctx);
  if (!p.webhook) throw new HttpError("not_found");
  return p.webhook(ctx.request, ctx.env, ctx.waitUntil);
}
