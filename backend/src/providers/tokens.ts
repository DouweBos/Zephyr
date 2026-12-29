import type { Activity } from "../activity";
import { open, seal } from "../crypto";
import type { Env } from "../env";
import type { Provider, TokenSet } from "./provider";

/** Refresh this long before expiry so a token can't lapse mid-request. */
const REFRESH_MARGIN_MS = 5 * 60 * 1000;

const tokenKey = (provider: string, userId: string) => `tokens:${provider}:${userId}`;

export async function getTokens(env: Env, provider: string, userId: string): Promise<TokenSet | null> {
  const key = tokenKey(provider, userId);
  const sealed = await env.KV.get(key);
  if (!sealed) return null;
  return JSON.parse(await open(env.TOKEN_ENCRYPTION_KEY, sealed, key)) as TokenSet;
}

export async function putTokens(env: Env, provider: string, userId: string, token: TokenSet): Promise<void> {
  const key = tokenKey(provider, userId);
  await env.KV.put(key, await seal(env.TOKEN_ENCRYPTION_KEY, JSON.stringify(token), key));
}

export async function deleteTokens(env: Env, provider: string, userId: string): Promise<void> {
  await env.KV.delete(tokenKey(provider, userId));
}

/** The stored token, refreshed and persisted when it is (nearly) expired. */
export async function validToken(env: Env, provider: Provider, userId: string, now = Date.now()) {
  const token = await getTokens(env, provider.id, userId);
  if (!token) return null;
  if (token.expiresAt - REFRESH_MARGIN_MS > now) return token;
  const fresh = await provider.refresh(env, token);
  await putTokens(env, provider.id, userId, fresh);
  return fresh;
}

// --- D1: links and webhook-delivered activities --------------------------------

export async function userForExternal(env: Env, provider: string, externalUserId: string): Promise<string | null> {
  const row = await env.DB.prepare("SELECT user_id FROM provider_links WHERE provider = ? AND external_user_id = ?")
    .bind(provider, externalUserId)
    .first<{ user_id: string }>();
  return row?.user_id ?? null;
}

export async function linkFor(env: Env, provider: string, userId: string) {
  return env.DB.prepare(
    "SELECT external_user_id, connected_at FROM provider_links WHERE provider = ? AND user_id = ? ORDER BY connected_at DESC LIMIT 1",
  )
    .bind(provider, userId)
    .first<{ external_user_id: string; connected_at: number }>();
}

export async function saveLink(env: Env, provider: string, externalUserId: string, userId: string, now: number) {
  const previous = await userForExternal(env, provider, externalUserId);
  // One athlete maps to one Zephyr user; a re-link from another account moves it.
  if (previous && previous !== userId) await deleteTokens(env, provider, previous);
  await env.DB.batch([
    env.DB.prepare("DELETE FROM provider_links WHERE provider = ? AND (user_id = ? OR external_user_id = ?)").bind(
      provider,
      userId,
      externalUserId,
    ),
    env.DB.prepare(
      "INSERT INTO provider_links (provider, external_user_id, user_id, connected_at) VALUES (?, ?, ?, ?)",
    ).bind(provider, externalUserId, userId, now),
  ]);
}

/** Drops tokens, link and stored activities; providers' terms require deleting data on disconnect. */
export async function disconnect(env: Env, provider: string, userId: string): Promise<void> {
  await deleteTokens(env, provider, userId);
  await env.DB.batch([
    env.DB.prepare("DELETE FROM provider_links WHERE provider = ? AND user_id = ?").bind(provider, userId),
    env.DB.prepare("DELETE FROM provider_activities WHERE provider = ? AND user_id = ?").bind(provider, userId),
  ]);
}

export async function disconnectExternal(env: Env, provider: string, externalUserId: string): Promise<void> {
  const userId = await userForExternal(env, provider, externalUserId);
  if (userId) await disconnect(env, provider, userId);
}

export async function storeActivity(env: Env, userId: string, provider: string, activity: Activity, now: number) {
  await env.DB.prepare(
    "INSERT INTO provider_activities (user_id, provider, external_id, payload, received_at) VALUES (?, ?, ?, ?, ?) " +
      "ON CONFLICT(user_id, provider, external_id) DO UPDATE SET payload = excluded.payload, received_at = excluded.received_at",
  )
    .bind(userId, provider, activity.externalId ?? activity.id, JSON.stringify(activity), now)
    .run();
}

export async function removeActivity(env: Env, userId: string, provider: string, externalId: string) {
  await env.DB.prepare("DELETE FROM provider_activities WHERE user_id = ? AND provider = ? AND external_id = ?")
    .bind(userId, provider, externalId)
    .run();
}

export async function storedActivities(env: Env, userId: string, provider: string): Promise<Activity[]> {
  const { results } = await env.DB.prepare(
    "SELECT payload FROM provider_activities WHERE user_id = ? AND provider = ?",
  )
    .bind(userId, provider)
    .all<{ payload: string }>();
  return results.map((r) => JSON.parse(r.payload) as Activity);
}
