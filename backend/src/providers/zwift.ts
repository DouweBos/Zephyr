import {
  type Activity,
  activityId,
  makeActivity,
  num,
  type PlannedWorkout,
  type Sport,
  type WorkoutResult,
} from "../activity";
import { b64urlDecode } from "../auth";
import type { Env } from "../env";
import { HttpError, isRecord, json } from "../http";
import { expiresAtFrom, getJson, hmacSha256Hex, postForm, timingSafeEqual } from "./oauth";
import type { Provider, TokenSet } from "./provider";
import { ingestRides } from "./ingest";
import { storeActivity, userForExternal } from "./tokens";

/**
 * Zwift has no public API; these model the partner Link API (behind partner approval).
 * Confirm every endpoint and payload shape once partner access is granted.
 */
const ZWIFT = {
  authorize: "https://secure.zwift.com/auth/realms/zwift/protocol/openid-connect/auth",
  token: "https://secure.zwift.com/auth/realms/zwift/protocol/openid-connect/token",
  revoke: "https://secure.zwift.com/auth/realms/zwift/protocol/openid-connect/revoke",
  activities: (base: string) => `${base}/api/link/activities`,
  workouts: (base: string) => `${base}/api/link/workouts`,
  defaultBase: "https://us-or-rly101.zwift.com",
};

const apiBase = (env: Env) => (env.ZWIFT_API_BASE || ZWIFT.defaultBase).replace(/\/$/, "");

function xmlEscape(s: string): string {
  return s.replace(/[<>&"']/g, (c) => ({ "<": "&lt;", ">": "&gt;", "&": "&amp;", '"': "&quot;", "'": "&apos;" })[c]!);
}

const frac = (watts: number, ftp: number) => (watts / ftp).toFixed(3);

/** ZWO with power as a fraction of `ftp` plus `ftpOverride`, so Zwift rides the app's absolute watts. */
export function toZwo(w: PlannedWorkout): string {
  const steps = w.steps.map((s) => {
    const d = Math.round(s.durationSec);
    const cadence = s.cadence !== null ? ` Cadence="${Math.round(s.cadence)}"` : "";
    switch (s.kind) {
      case "warmup":
        return `<Warmup Duration="${d}" PowerLow="${frac(s.targetWattsLow, w.ftp)}" PowerHigh="${frac(s.targetWattsHigh, w.ftp)}"${cadence}/>`;
      case "cooldown":
        // ZWO ramps from PowerLow to PowerHigh, so a cooldown starts at the high target.
        return `<Cooldown Duration="${d}" PowerLow="${frac(s.targetWattsHigh, w.ftp)}" PowerHigh="${frac(s.targetWattsLow, w.ftp)}"${cadence}/>`;
      default:
        // No target (all-out efforts, open rest): the rider rides free.
        if (s.targetWattsHigh === 0) return `<FreeRide Duration="${d}"${cadence}/>`;
        return `<SteadyState Duration="${d}" Power="${frac((s.targetWattsLow + s.targetWattsHigh) / 2, w.ftp)}"${cadence}/>`;
    }
  });
  return [
    "<workout_file>",
    "  <author>Zephyr</author>",
    `  <name>${xmlEscape(w.name)}</name>`,
    `  <description>${xmlEscape(w.description)}</description>`,
    "  <sportType>bike</sportType>",
    `  <ftpOverride>${Math.round(w.ftp)}</ftpOverride>`,
    "  <tags/>",
    "  <workout>",
    ...steps.map((s) => `    ${s}`),
    "  </workout>",
    "</workout_file>",
  ].join("\n");
}

export function zwiftSport(sport: unknown): Sport {
  const s = String(sport ?? "CYCLING").toUpperCase();
  return s === "CYCLING" ? "virtualRide" : "other";
}

/** Shape of Zwift's activity JSON (as seen in the game's own API). */
export function mapZwiftActivity(raw: Record<string, unknown>): Activity {
  const externalId = String(raw.id_str ?? raw.id);
  const start = Date.parse(String(raw.startDate));
  const end = raw.endDate ? Date.parse(String(raw.endDate)) : NaN;
  const movingMs = num(raw.movingTimeInMs);
  const durationSec = Number.isFinite(end) ? (end - start) / 1000 : (movingMs ?? 0) / 1000;
  const avgPower = num(raw.avgWatts);
  return makeActivity({
    id: activityId("zwift", externalId),
    source: "zwift",
    externalId,
    name: String(raw.name ?? "Zwift ride"),
    sport: zwiftSport(raw.sport),
    startDate: new Date(start).toISOString(),
    durationSec,
    movingSec: movingMs !== null ? Math.round(movingMs / 1000) : null,
    distanceM: num(raw.distanceInMeters),
    elevationM: num(raw.totalElevation),
    avgPower,
    normalizedPower: num(raw.normalizedPower),
    avgHeartRate: num(raw.avgHeartRate),
    maxHeartRate: num(raw.maxHeartRate),
    avgCadence: num(raw.avgCadenceInRotationsPerMinute),
    kilojoules: avgPower !== null ? Math.round((avgPower * durationSec) / 1000) : null,
  });
}

/** Athlete id and name come from the Keycloak access token's claims. */
function tokenFrom(body: Record<string, unknown>, previous?: TokenSet): TokenSet {
  if (typeof body.access_token !== "string") throw new HttpError("provider_error");
  let claims: Record<string, unknown> = {};
  const bytes = b64urlDecode(body.access_token.split(".")[1] ?? "");
  try {
    if (bytes) claims = JSON.parse(new TextDecoder().decode(bytes));
  } catch {
    // Opaque token: keep what we knew.
  }
  const name = claims.name ?? claims.preferred_username;
  return {
    accessToken: body.access_token,
    refreshToken: typeof body.refresh_token === "string" ? body.refresh_token : (previous?.refreshToken ?? null),
    expiresAt: expiresAtFrom(body),
    athleteId: typeof claims.sub === "string" ? claims.sub : (previous?.athleteId ?? ""),
    athleteName: typeof name === "string" ? name : (previous?.athleteName ?? null),
  };
}

export async function verifyZwiftSignature(secret: string, body: ArrayBuffer, header: string | null) {
  if (!header) return false;
  const expected = await hmacSha256Hex(secret, body);
  return timingSafeEqual(expected, header.trim().toLowerCase().replace(/^sha256=/, ""));
}

export const zwift: Provider = {
  id: "zwift",
  name: "Zwift",
  capabilities: ["activities", "workouts", "webhooks"],
  pkce: false,

  configured: (env) => Boolean(env.ZWIFT_CLIENT_ID && env.ZWIFT_CLIENT_SECRET),

  authorizeUrl(env, state, redirectUri) {
    const q = new URLSearchParams({
      client_id: env.ZWIFT_CLIENT_ID ?? "",
      response_type: "code",
      redirect_uri: redirectUri,
      scope: "openid",
      state,
    });
    return `${ZWIFT.authorize}?${q}`;
  },

  async exchange(env, code, redirectUri) {
    return tokenFrom(
      await postForm(ZWIFT.token, {
        grant_type: "authorization_code",
        client_id: env.ZWIFT_CLIENT_ID ?? "",
        client_secret: env.ZWIFT_CLIENT_SECRET ?? "",
        code,
        redirect_uri: redirectUri,
      }),
    );
  },

  async refresh(env, token) {
    if (!token.refreshToken) throw new HttpError("provider_error");
    const body = await postForm(ZWIFT.token, {
      grant_type: "refresh_token",
      client_id: env.ZWIFT_CLIENT_ID ?? "",
      client_secret: env.ZWIFT_CLIENT_SECRET ?? "",
      refresh_token: token.refreshToken,
    });
    return tokenFrom(body, token);
  },

  async deauthorize(env, token) {
    if (!token.refreshToken) return;
    await postForm(ZWIFT.revoke, {
      client_id: env.ZWIFT_CLIENT_ID ?? "",
      client_secret: env.ZWIFT_CLIENT_SECRET ?? "",
      token: token.refreshToken,
      token_type_hint: "refresh_token",
    });
  },

  async fetchActivities(env, token, after) {
    const body = await getJson(`${ZWIFT.activities(apiBase(env))}?after=${Math.floor(after)}`, token.accessToken);
    const list = Array.isArray(body) ? body : isRecord(body) && Array.isArray(body.activities) ? body.activities : null;
    if (!list) throw new HttpError("provider_error");
    return list.filter(isRecord).map(mapZwiftActivity);
  },

  async pushWorkouts(env, token, workouts) {
    const results: WorkoutResult[] = [];
    for (const w of workouts) {
      try {
        const res = await fetch(ZWIFT.workouts(apiBase(env)), {
          method: "POST",
          headers: { authorization: `Bearer ${token.accessToken}`, "content-type": "application/json", accept: "application/json" },
          body: JSON.stringify({ externalId: w.id, name: w.name, scheduledDate: w.date, format: "zwo", workout: toZwo(w) }),
        });
        if (!res.ok) throw new Error(`zwift ${res.status}`);
        const created = (await res.json().catch(() => ({}))) as Record<string, unknown>;
        const externalId = created.id ?? created.workoutId;
        results.push({ id: w.id, externalId: externalId !== undefined ? String(externalId) : null, status: "sent", message: null });
      } catch (err) {
        results.push({ id: w.id, externalId: null, status: "failed", message: (err as Error).message });
      }
    }
    return results;
  },

  async webhook(request, env) {
    if (request.method !== "POST") throw new HttpError("not_found");
    const raw = await request.arrayBuffer();
    const secret = env.ZWIFT_WEBHOOK_SECRET;
    if (!secret || !(await verifyZwiftSignature(secret, raw, request.headers.get("x-zwift-signature")))) {
      throw new HttpError("unauthorized");
    }
    let body: unknown;
    try {
      body = JSON.parse(new TextDecoder().decode(raw));
    } catch {
      throw new HttpError("bad_request");
    }
    if (!isRecord(body)) throw new HttpError("bad_request");
    const items = Array.isArray(body.activities) ? body.activities : isRecord(body.activity) ? [body.activity] : [];
    let stored = 0;
    for (const item of items.filter(isRecord)) {
      const athlete = String(item.profileId ?? item.userId ?? body.userId ?? body.profileId ?? "");
      const userId = athlete ? await userForExternal(env, "zwift", athlete) : null;
      if (!userId) continue;
      const activity = mapZwiftActivity(item);
      await storeActivity(env, userId, "zwift", activity, Date.now());
      await ingestRides(env, userId, [activity]);
      stored += 1;
    }
    return json({ ok: true, stored });
  },
};
