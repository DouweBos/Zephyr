import type { Ctx } from "./context";
import type { Env } from "./env";
import { HttpError, isRecord, json, readJson } from "./http";

/**
 * Pushes to the rider's iPhone through APNs, as Argus's relay does: only the team that owns the app's bundle id can
 * push to it, so the key stays here. The phone registers its tokens under the rider's account; the Mac (signed in as
 * the same rider) sends the companion's Live Activity updates and a ride's level or badge, and nobody else can.
 */

type Environment = "production" | "sandbox";

interface ActivityToken {
  userId: string;
  environment: Environment;
}

interface DeviceToken {
  token: string;
  environment: Environment;
  updatedAt: number;
}

/** A ride's activity lasts a few hours; its token is forgotten well after. */
const ACTIVITY_TTL_S = 12 * 60 * 60;
const DEVICE_TTL_S = 90 * 24 * 60 * 60;
const MAX_DEVICES = 8;
/** APNs takes 4 KB; the content-state is the companion's small summary. */
const MAX_PAYLOAD_BYTES = 4000;
/** APNs wants a fresh provider token at least hourly and no more than every 20 minutes. */
const JWT_LIFETIME_MS = 50 * 60 * 1000;

const activityKey = (token: string) => `push:activity:${token}`;
const devicesKey = (userId: string) => `push:devices:${userId}`;

function isToken(value: unknown): value is string {
  return typeof value === "string" && /^[0-9a-f]{32,200}$/i.test(value);
}

function environmentOf(value: unknown): Environment {
  return value === "sandbox" ? "sandbox" : "production";
}

/** `POST /api/push/tokens`: `{ token, kind: "activity" | "device", environment }`. */
export async function registerToken(ctx: Ctx): Promise<Response> {
  const body = await readJson(ctx.request, 4096);
  if (!isRecord(body) || !isToken(body.token)) throw new HttpError("bad_request");
  const environment = environmentOf(body.environment);
  if (body.kind === "activity") {
    const record: ActivityToken = { userId: ctx.userId, environment };
    await ctx.env.KV.put(activityKey(body.token), JSON.stringify(record), { expirationTtl: ACTIVITY_TTL_S });
  } else if (body.kind === "device") {
    const devices = await readDevices(ctx.env, ctx.userId);
    const others = devices.filter((d) => d.token !== body.token);
    const next = [{ token: body.token, environment, updatedAt: ctx.now }, ...others].slice(0, MAX_DEVICES);
    await ctx.env.KV.put(devicesKey(ctx.userId), JSON.stringify(next), { expirationTtl: DEVICE_TTL_S });
  } else {
    throw new HttpError("bad_request");
  }
  return json({ ok: true });
}

/** `DELETE /api/push/tokens/:token`: a device token the phone no longer wants pushed. */
export async function unregisterToken(ctx: Ctx): Promise<Response> {
  const token = ctx.params[0];
  const devices = await readDevices(ctx.env, ctx.userId);
  await ctx.env.KV.put(devicesKey(ctx.userId), JSON.stringify(devices.filter((d) => d.token !== token)), {
    expirationTtl: DEVICE_TTL_S,
  });
  const activity = await ctx.env.KV.get<ActivityToken>(activityKey(token), "json");
  if (activity?.userId === ctx.userId) await ctx.env.KV.delete(activityKey(token));
  return json({ ok: true });
}

/**
 * `POST /api/push/activity`: `{ token, event: "update" | "end", contentState, staleDate?, dismissalDate?, alert? }`, the
 * companion's Live Activity kept current from the Mac while the phone is locked. Dates are seconds since 1970.
 */
export async function pushActivity(ctx: Ctx): Promise<Response> {
  const config = apnsConfig(ctx.env);
  const body = await readJson(ctx.request, 8192);
  if (!isRecord(body) || !isToken(body.token) || !isRecord(body.contentState)) throw new HttpError("bad_request");
  if (body.event !== "update" && body.event !== "end") throw new HttpError("bad_request");
  const registered = await ctx.env.KV.get<ActivityToken>(activityKey(body.token), "json");
  // Another rider's token, or one never registered, reads as missing: nothing says it exists.
  if (!registered || registered.userId !== ctx.userId) throw new HttpError("not_found");
  const aps: Record<string, unknown> = {
    timestamp: Math.floor(ctx.now / 1000),
    event: body.event,
    "content-state": body.contentState,
  };
  if (typeof body.staleDate === "number") aps["stale-date"] = Math.floor(body.staleDate);
  if (body.event === "end" && typeof body.dismissalDate === "number") aps["dismissal-date"] = Math.floor(body.dismissalDate);
  const payload = JSON.stringify({ aps });
  if (new TextEncoder().encode(payload).byteLength > MAX_PAYLOAD_BYTES) throw new HttpError("too_large");
  const result = await sendAPNs(config, body.token, registered.environment, payload, {
    "apns-push-type": "liveactivity",
    "apns-topic": `${config.topic}.push-type.liveactivity`,
    // A new interval or the finish goes at once; the numbers in between can wait for the phone's power budget.
    "apns-priority": body.urgent === true ? "10" : "5",
  });
  if (result.environment !== registered.environment) {
    await ctx.env.KV.put(activityKey(body.token), JSON.stringify({ ...registered, environment: result.environment }), {
      expirationTtl: ACTIVITY_TTL_S,
    });
  }
  if (result.gone) {
    await ctx.env.KV.delete(activityKey(body.token));
    return json({ delivered: false, reason: result.reason }, 410);
  }
  if (!result.ok) throw new HttpError("provider_error", `apns ${result.reason}`);
  return json({ delivered: true });
}

/** `POST /api/push/notify`: `{ title, body }`, an alert on each of the rider's phones. */
export async function pushNotify(ctx: Ctx): Promise<Response> {
  const body = await readJson(ctx.request, 4096);
  if (!isRecord(body) || typeof body.title !== "string" || typeof body.body !== "string") throw new HttpError("bad_request");
  return json(await notifyRider(ctx.env, ctx.userId, body.title, body.body));
}

/** An alert on each of the rider's phones (a level or badge from a ride), forgetting tokens APNs calls gone. */
export async function notifyRider(env: Env, userId: string, title: string, text: string) {
  const config = apnsConfig(env);
  const payload = JSON.stringify({
    aps: { alert: { title: title.slice(0, 120), body: text.slice(0, 400) }, sound: "default" },
  });
  const devices = await readDevices(env, userId);
  let delivered = 0;
  const kept: DeviceToken[] = [];
  for (const device of devices) {
    const result = await sendAPNs(config, device.token, device.environment, payload, {
      "apns-push-type": "alert",
      "apns-topic": config.topic,
      "apns-priority": "10",
    });
    if (result.ok) delivered += 1;
    if (!result.gone) kept.push({ ...device, environment: result.environment });
  }
  if (kept.length !== devices.length || kept.some((d, i) => d.environment !== devices[i]?.environment)) {
    await env.KV.put(devicesKey(userId), JSON.stringify(kept), { expirationTtl: DEVICE_TTL_S });
  }
  return { delivered, devices: devices.length };
}

async function readDevices(env: Env, userId: string): Promise<DeviceToken[]> {
  const stored = await env.KV.get<DeviceToken[]>(devicesKey(userId), "json");
  return Array.isArray(stored) ? stored : [];
}

interface APNsConfig {
  key: string;
  keyId: string;
  teamId: string;
  topic: string;
}

/** The APNs auth key (.p8), its key id and the team id are Worker secrets; without them push is off, not broken. */
function apnsConfig(env: Env): APNsConfig {
  if (!env.APNS_AUTH_KEY || !env.APNS_KEY_ID || !env.APNS_TEAM_ID) {
    throw new HttpError("unavailable", "push not configured");
  }
  return { key: env.APNS_AUTH_KEY, keyId: env.APNS_KEY_ID, teamId: env.APNS_TEAM_ID, topic: env.APNS_TOPIC || "dev.houwert.zephyr" };
}

interface SendResult {
  ok: boolean;
  /** The token is dead (uninstalled, activity ended): forget it. */
  gone: boolean;
  environment: Environment;
  reason?: string;
}

const HOSTS: Record<Environment, string> = {
  production: "https://api.push.apple.com",
  sandbox: "https://api.sandbox.push.apple.com",
};

/** Sends once, and once more to the other environment when APNs says the token belongs there (a Debug build's). */
async function sendAPNs(
  config: APNsConfig,
  token: string,
  environment: Environment,
  payload: string,
  headers: Record<string, string>,
): Promise<SendResult> {
  const first = await sendOnce(config, token, environment, payload, headers);
  if (first.ok || first.reason !== "BadDeviceToken") return first;
  const other: Environment = environment === "production" ? "sandbox" : "production";
  const second = await sendOnce(config, token, other, payload, headers);
  return second.ok ? second : first;
}

async function sendOnce(
  config: APNsConfig,
  token: string,
  environment: Environment,
  payload: string,
  headers: Record<string, string>,
): Promise<SendResult> {
  const res = await fetch(`${HOSTS[environment]}/3/device/${token}`, {
    method: "POST",
    headers: { authorization: `bearer ${await providerToken(config)}`, "content-type": "application/json", ...headers },
    body: payload,
  });
  if (res.ok) return { ok: true, gone: false, environment };
  const reason = ((await res.json().catch(() => ({}))) as { reason?: string }).reason ?? `HTTP ${res.status}`;
  return { ok: false, gone: res.status === 410 || reason === "Unregistered", environment, reason };
}

let cached: { keyId: string; jwt: string; at: number } | null = null;

/** ES256 provider token, kept for 50 minutes. */
export async function providerToken(config: APNsConfig, now = Date.now()): Promise<string> {
  if (cached && cached.keyId === config.keyId && now - cached.at < JWT_LIFETIME_MS) return cached.jwt;
  const pem = config.key.replace(/-----[A-Z ]+-----/g, "").replace(/\s+/g, "");
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const b64url = (bytes: Uint8Array) => btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
  const text = (value: unknown) => b64url(new TextEncoder().encode(JSON.stringify(value)));
  const unsigned = `${text({ alg: "ES256", kid: config.keyId })}.${text({ iss: config.teamId, iat: Math.floor(now / 1000) })}`;
  const signature = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(unsigned));
  const jwt = `${unsigned}.${b64url(new Uint8Array(signature))}`;
  cached = { keyId: config.keyId, jwt, at: now };
  return jwt;
}

export function resetProviderTokenForTests() {
  cached = null;
}
