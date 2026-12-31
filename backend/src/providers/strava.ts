import { type Activity, activityId, type Lap, makeActivity, num, numArray, type Sport, type Streams } from "../activity";
import type { WaitUntil } from "../context";
import type { Env } from "../env";
import { HttpError, isRecord, json } from "../http";
import { expiresAtFrom, getJson, postForm } from "./oauth";
import type { Provider, TokenSet } from "./provider";
import { forgetRide, ingestRides } from "./ingest";
import { disconnectExternal, removeActivity, storeActivity, storedActivities, userForExternal, validToken } from "./tokens";

const AUTHORIZE_URL = "https://www.strava.com/oauth/authorize";
const TOKEN_URL = "https://www.strava.com/oauth/token";
const DEAUTHORIZE_URL = "https://www.strava.com/oauth/deauthorize";
const API = "https://www.strava.com/api/v3";
/** Strava allows 100 requests / 15 min per app; cap detail+stream fetches per list call. */
const MAX_DETAIL_FETCHES = 8;

const RIDE_TYPES = new Set(["Ride", "GravelRide", "MountainBikeRide", "EBikeRide", "EMountainBikeRide", "Velomobile"]);

export function stravaSport(raw: Record<string, unknown>): Sport {
  const type = String(raw.sport_type ?? raw.type ?? "");
  if (type === "VirtualRide") return "virtualRide";
  if (RIDE_TYPES.has(type)) return "ride";
  if (type === "WeightTraining") return "strength";
  return "other";
}

function tokenFrom(body: Record<string, unknown>, previous?: TokenSet): TokenSet {
  const athlete = isRecord(body.athlete) ? body.athlete : null;
  if (typeof body.access_token !== "string") throw new HttpError("provider_error");
  const name = athlete ? [athlete.firstname, athlete.lastname].filter((s) => typeof s === "string" && s).join(" ") : "";
  return {
    accessToken: body.access_token,
    refreshToken: typeof body.refresh_token === "string" ? body.refresh_token : (previous?.refreshToken ?? null),
    expiresAt: expiresAtFrom(body),
    athleteId: athlete ? String(athlete.id) : (previous?.athleteId ?? ""),
    athleteName: name || previous?.athleteName || null,
  };
}

function streamData(streams: unknown, key: string): unknown[] | null {
  if (!isRecord(streams)) return null;
  const s = streams[key];
  return isRecord(s) && Array.isArray(s.data) ? s.data : null;
}

export function mapStravaStreams(raw: unknown): Streams | null {
  const time = numArray(streamData(raw, "time"));
  if (!time) return null;
  const latlng = streamData(raw, "latlng");
  return {
    time,
    power: numArray(streamData(raw, "watts")),
    heartRate: numArray(streamData(raw, "heartrate")),
    cadence: numArray(streamData(raw, "cadence")),
    distance: numArray(streamData(raw, "distance")),
    altitude: numArray(streamData(raw, "altitude")),
    latlng: latlng
      ? latlng.filter((p): p is [number, number] => Array.isArray(p) && p.length === 2).map(([a, b]) => [a, b])
      : null,
  };
}

/** Maps a summary or detailed activity; streams are attached when fetched separately. */
export function mapStravaActivity(raw: Record<string, unknown>, streams: Streams | null = null): Activity {
  const externalId = String(raw.id);
  const start = Date.parse(String(raw.start_date));
  const laps: Lap[] = Array.isArray(raw.laps)
    ? raw.laps.filter(isRecord).map((lap) => ({
        startSec: Math.max(0, Math.round((Date.parse(String(lap.start_date)) - start) / 1000)) || 0,
        durationSec: num(lap.elapsed_time) ?? 0,
        avgPower: num(lap.average_watts),
        avgHeartRate: num(lap.average_heartrate),
      }))
    : [];
  return makeActivity({
    id: activityId("strava", externalId),
    source: "strava",
    externalId,
    name: String(raw.name ?? "Ride"),
    sport: stravaSport(raw),
    startDate: new Date(start).toISOString(),
    durationSec: num(raw.elapsed_time) ?? 0,
    movingSec: num(raw.moving_time),
    distanceM: num(raw.distance),
    elevationM: num(raw.total_elevation_gain),
    avgPower: num(raw.average_watts),
    normalizedPower: num(raw.weighted_average_watts),
    avgHeartRate: num(raw.average_heartrate),
    maxHeartRate: num(raw.max_heartrate),
    avgCadence: num(raw.average_cadence),
    kilojoules: num(raw.kilojoules),
    streams,
    laps,
  });
}

async function fetchFull(token: TokenSet, externalId: string): Promise<Activity> {
  const detail = await getJson(`${API}/activities/${externalId}`, token.accessToken);
  if (!isRecord(detail)) throw new HttpError("provider_error");
  let streams: Streams | null = null;
  try {
    streams = mapStravaStreams(
      await getJson(
        `${API}/activities/${externalId}/streams?keys=time,watts,heartrate,cadence,latlng,distance,altitude&key_by_type=true`,
        token.accessToken,
      ),
    );
  } catch (err) {
    // Manual activities have no streams (404); the summary is still useful.
    if (!(err instanceof HttpError && err.code === "not_found")) throw err;
  }
  return mapStravaActivity(detail, streams);
}

async function handleEvent(env: Env, event: Record<string, unknown>): Promise<void> {
  const ownerId = String(event.owner_id ?? "");
  if (event.object_type === "athlete") {
    const updates = isRecord(event.updates) ? event.updates : {};
    if (String(updates.authorized) === "false") await disconnectExternal(env, "strava", ownerId);
    return;
  }
  if (event.object_type !== "activity") return;
  const userId = await userForExternal(env, "strava", ownerId);
  if (!userId) return;
  const externalId = String(event.object_id);
  if (event.aspect_type === "delete") {
    await removeActivity(env, userId, "strava", externalId);
    return forgetRide(env, userId, activityId("strava", externalId));
  }
  const token = await validToken(env, strava, userId);
  if (!token) return;
  const activity = await fetchFull(token, externalId);
  await storeActivity(env, userId, "strava", activity, Date.now());
  await ingestRides(env, userId, [activity]);
}

export const strava: Provider = {
  id: "strava",
  name: "Strava",
  capabilities: ["activities", "webhooks", "uploads"],
  pkce: false,

  configured: (env) => Boolean(env.STRAVA_CLIENT_ID && env.STRAVA_CLIENT_SECRET),

  authorizeUrl(env, state, redirectUri) {
    const q = new URLSearchParams({
      client_id: env.STRAVA_CLIENT_ID ?? "",
      redirect_uri: redirectUri,
      response_type: "code",
      approval_prompt: "auto",
      scope: "read,activity:read_all,activity:write",
      state,
    });
    return `${AUTHORIZE_URL}?${q}`;
  },

  async exchange(env, code) {
    const body = await postForm(TOKEN_URL, {
      client_id: env.STRAVA_CLIENT_ID ?? "",
      client_secret: env.STRAVA_CLIENT_SECRET ?? "",
      code,
      grant_type: "authorization_code",
    });
    return tokenFrom(body);
  },

  async refresh(env, token) {
    if (!token.refreshToken) throw new HttpError("provider_error");
    const body = await postForm(TOKEN_URL, {
      client_id: env.STRAVA_CLIENT_ID ?? "",
      client_secret: env.STRAVA_CLIENT_SECRET ?? "",
      grant_type: "refresh_token",
      refresh_token: token.refreshToken,
    });
    return tokenFrom(body, token);
  },

  /**
   * Strava processes uploads after answering, and spots a duplicate then, so a retried file never doubles a ride.
   * A token without activity:write (connected before Zephyr asked for it) is refused for good: reconnecting fixes it.
   */
  async uploadRide(_env, token, activityId, file, format = "fit", name) {
    const form = new FormData();
    form.append("file", new Blob([file], { type: "application/octet-stream" }), `${activityId}.${format}`);
    form.append("data_type", format);
    form.append("external_id", `zephyr-${activityId}`);
    // Strava's uploads take a name but no visibility: a private ride follows the rider's Strava default.
    if (name) form.append("name", name);
    const res = await fetch(`${API}/uploads`, {
      method: "POST",
      headers: { authorization: `Bearer ${token.accessToken}`, accept: "application/json" },
      body: form,
    });
    if (res.ok) {
      const body = (await res.json().catch(() => null)) as unknown;
      return { externalId: isRecord(body) && body.id_str !== undefined ? String(body.id_str) : null, permanent: false };
    }
    if ([400, 401, 403, 415, 422].includes(res.status)) return { externalId: null, permanent: true };
    throw new HttpError("provider_error", `strava upload ${res.status}`);
  },

  async deauthorize(_env, token) {
    await postForm(DEAUTHORIZE_URL, { access_token: token.accessToken });
  },

  async fetchActivities(env, token, after, userId) {
    const list = await getJson(`${API}/athlete/activities?after=${Math.floor(after)}&per_page=50`, token.accessToken);
    if (!Array.isArray(list)) throw new HttpError("provider_error");
    const stored = new Map((await storedActivities(env, userId, "strava")).map((a) => [a.externalId, a]));
    const out: Activity[] = [];
    let budget = MAX_DETAIL_FETCHES;
    for (const raw of list.filter(isRecord)) {
      const externalId = String(raw.id);
      const cached = stored.get(externalId);
      if (cached?.streams) {
        out.push(cached);
        continue;
      }
      const summary = mapStravaActivity(raw);
      // Streams feed the app's power curve and eFTP, so fetch them for rides while budget lasts and keep them.
      if (budget > 0 && (summary.sport === "ride" || summary.sport === "virtualRide")) {
        budget -= 1;
        try {
          const full = await fetchFull(token, externalId);
          await storeActivity(env, userId, "strava", full, Date.now());
          out.push(full);
          continue;
        } catch {
          // Fall back to the summary; the next sync retries.
        }
      }
      out.push(summary);
    }
    return out;
  },

  async webhook(request: Request, env: Env, waitUntil: WaitUntil) {
    const url = new URL(request.url);
    if (request.method === "GET") {
      const verify = url.searchParams.get("hub.verify_token");
      const expected = env.STRAVA_WEBHOOK_VERIFY_TOKEN;
      if (url.searchParams.get("hub.mode") !== "subscribe" || !expected || verify !== expected) {
        throw new HttpError("unauthorized");
      }
      return json({ "hub.challenge": url.searchParams.get("hub.challenge") ?? "" });
    }
    let event: unknown;
    try {
      event = await request.json();
    } catch {
      throw new HttpError("bad_request");
    }
    // Strava wants a 200 within 2 s; the fetches happen after responding.
    if (isRecord(event)) {
      waitUntil(handleEvent(env, event).catch((err) => console.error("strava webhook", err)));
    }
    return json({ ok: true });
  },
};
