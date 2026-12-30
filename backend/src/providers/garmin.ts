import {
  type Activity,
  activityId,
  isoFromEpochSeconds,
  type Lap,
  makeActivity,
  normalizedPower,
  num,
  type PlannedWorkout,
  type Sport,
  type StepKind,
  type Streams,
  type WorkoutResult,
} from "../activity";
import type { Env } from "../env";
import { HttpError, isRecord, json } from "../http";
import { expiresAtFrom, getJson, postForm } from "./oauth";
import type { Provider, TokenSet } from "./provider";
import { ingestRides } from "./ingest";
import { disconnectExternal, storeActivity, storedActivities, userForExternal, validToken } from "./tokens";

const AUTHORIZE_URL = "https://connect.garmin.com/oauth2Confirm";
const TOKEN_URL = "https://diauth.garmin.com/di-oauth2-service/oauth/token";
const WELLNESS = "https://apis.garmin.com/wellness-api/rest";
const WORKOUT_URL = "https://apis.garmin.com/workoutportal/workout/v2";
const SCHEDULE_URL = "https://apis.garmin.com/training-api/schedule/";
/** Garmin caps a backfill request at 30 days. */
const BACKFILL_WINDOW_S = 30 * 24 * 3600;

const VIRTUAL = new Set(["VIRTUAL_RIDE", "INDOOR_CYCLING"]);
const RIDES = new Set([
  "CYCLING", "ROAD_BIKING", "MOUNTAIN_BIKING", "GRAVEL_CYCLING", "CYCLOCROSS", "TRACK_CYCLING",
  "RECUMBENT_CYCLING", "BMX", "E_BIKE_FITNESS", "E_BIKE_MOUNTAIN", "HAND_CYCLING",
]);

export function garminSport(type: unknown): Sport {
  const t = String(type ?? "").toUpperCase();
  if (VIRTUAL.has(t)) return "virtualRide";
  if (RIDES.has(t)) return "ride";
  if (t === "STRENGTH_TRAINING") return "strength";
  return "other";
}

function externalIdOf(raw: Record<string, unknown>): string {
  if (raw.activityId !== undefined) return String(raw.activityId);
  return String(raw.summaryId ?? "").replace(/-detail$/, "");
}

function samplesToStreams(samples: Record<string, unknown>[], start: number): Streams | null {
  if (samples.length === 0) return null;
  const at = (s: Record<string, unknown>) => (num(s.startTimeInSeconds) ?? start) - start;
  const has = (key: string) => samples.some((s) => num(s[key]) !== null);
  const series = (key: string) => (has(key) ? samples.map((s) => num(s[key]) ?? 0) : null);
  const latlng = has("latitudeInDegree")
    ? samples
        .filter((s) => num(s.latitudeInDegree) !== null && num(s.longitudeInDegree) !== null)
        .map((s) => [num(s.latitudeInDegree)!, num(s.longitudeInDegree)!] as [number, number])
    : null;
  return {
    time: samples.map(at),
    power: series("powerInWatts"),
    heartRate: series("heartRate"),
    cadence: series("bikeCadenceInRPM"),
    distance: series("totalDistanceInMeters"),
    altitude: series("elevationInMeters"),
    latlng,
  };
}

function lapsFrom(raw: unknown, streams: Streams | null, start: number, duration: number): Lap[] {
  if (!Array.isArray(raw)) return [];
  const starts = raw.filter(isRecord).map((l) => (num(l.startTimeInSeconds) ?? start) - start).sort((a, b) => a - b);
  return starts.map((s, i) => {
    const end = starts[i + 1] ?? duration;
    const avg = (series: number[] | null | undefined) => {
      if (!series || !streams) return null;
      const vals = series.filter((_, j) => streams.time[j] >= s && streams.time[j] < end);
      return vals.length ? Math.round(vals.reduce((a, b) => a + b, 0) / vals.length) : null;
    };
    return { startSec: s, durationSec: end - s, avgPower: avg(streams?.power), avgHeartRate: avg(streams?.heartRate) };
  });
}

/** Maps an activity summary, or an activity-details item (`{ summary, samples, laps }`). */
export function mapGarminActivity(item: Record<string, unknown>): Activity {
  const summary = isRecord(item.summary) ? { ...item, ...item.summary } : item;
  const start = num(summary.startTimeInSeconds) ?? 0;
  const duration = num(summary.durationInSeconds) ?? 0;
  const samples = Array.isArray(item.samples) ? item.samples.filter(isRecord) : [];
  const streams = samplesToStreams(samples, start);
  const powerAvg =
    num(summary.averagePowerInWatts) ??
    (streams?.power ? Math.round(streams.power.reduce((a, b) => a + b, 0) / streams.power.length) : null);
  const externalId = externalIdOf(summary);
  return makeActivity({
    id: activityId("garmin", externalId),
    source: "garmin",
    externalId,
    name: String(summary.activityName ?? summary.activityType ?? "Ride"),
    sport: garminSport(summary.activityType),
    startDate: isoFromEpochSeconds(start),
    durationSec: duration,
    movingSec: num(summary.movingDurationInSeconds),
    distanceM: num(summary.distanceInMeters),
    elevationM: num(summary.totalElevationGainInMeters),
    avgPower: powerAvg,
    normalizedPower: num(summary.normalizedPowerInWatts) ?? (streams ? normalizedPower(streams.time, streams.power) : null),
    avgHeartRate: num(summary.averageHeartRateInBeatsPerMinute),
    maxHeartRate: num(summary.maxHeartRateInBeatsPerMinute),
    avgCadence: num(summary.averageBikeCadenceInRoundsPerMinute),
    kilojoules: powerAvg !== null ? Math.round((powerAvg * duration) / 1000) : null,
    streams,
    laps: lapsFrom(item.laps, streams, start, duration),
  });
}

const INTENSITY: Record<StepKind, string> = {
  warmup: "WARMUP",
  active: "INTERVAL",
  recovery: "RECOVERY",
  cooldown: "COOLDOWN",
  rest: "REST",
};

/** Training API v2 workout body: one cycling segment, time-based power-target steps. */
export function garminWorkoutBody(w: PlannedWorkout): Record<string, unknown> {
  return {
    workoutName: w.name.slice(0, 80),
    description: w.description.slice(0, 1024),
    sport: "CYCLING",
    estimatedDurationInSecs: w.steps.reduce((a, s) => a + s.durationSec, 0),
    workoutProvider: "Zephyr",
    workoutSourceId: "Zephyr",
    isSessionTransitionEnabled: false,
    segments: [
      {
        segmentOrder: 1,
        sport: "CYCLING",
        steps: w.steps.map((s, i) => {
          const open = s.targetWattsHigh === 0;
          return {
            type: "WorkoutStep",
            stepOrder: i + 1,
            intensity: INTENSITY[s.kind],
            durationType: "TIME",
            durationValue: Math.round(s.durationSec),
            targetType: open ? "OPEN" : "POWER",
            targetValueLow: open ? null : Math.round(s.targetWattsLow),
            targetValueHigh: open ? null : Math.round(s.targetWattsHigh),
            secondaryTargetType: s.cadence !== null ? "CADENCE" : null,
            secondaryTargetValueLow: s.cadence !== null ? Math.max(0, s.cadence - 5) : null,
            secondaryTargetValueHigh: s.cadence !== null ? s.cadence + 5 : null,
          };
        }),
      },
    ],
  };
}

async function postJson(url: string, token: TokenSet, body: unknown): Promise<unknown> {
  const res = await fetch(url, {
    method: "POST",
    headers: { authorization: `Bearer ${token.accessToken}`, "content-type": "application/json", accept: "application/json" },
    body: JSON.stringify(body),
  });
  if (!res.ok) throw new HttpError("provider_error", `garmin ${res.status}`);
  const text = await res.text();
  return text ? JSON.parse(text) : null;
}

/** Keeps streams from an earlier details push when a later summary-only push arrives. */
async function mergeAndStore(env: Env, userId: string, activity: Activity, now: number) {
  if (!activity.streams) {
    const existing = (await storedActivities(env, userId, "garmin")).find((a) => a.externalId === activity.externalId);
    if (existing?.streams) activity = { ...activity, streams: existing.streams, laps: existing.laps };
  }
  await storeActivity(env, userId, "garmin", activity, now);
  await ingestRides(env, userId, [activity]);
}

const ACTIVITY_KEYS = ["activities", "activityDetails", "manuallyUpdatedActivities"];

async function handlePush(env: Env, body: Record<string, unknown>): Promise<void> {
  for (const d of Array.isArray(body.deregistrations) ? body.deregistrations.filter(isRecord) : []) {
    await disconnectExternal(env, "garmin", String(d.userId));
  }
  for (const key of ACTIVITY_KEYS) {
    const items = Array.isArray(body[key]) ? (body[key] as unknown[]).filter(isRecord) : [];
    for (const item of items) {
      const userId = await userForExternal(env, "garmin", String(item.userId));
      if (!userId) continue;
      // Ping mode: the item only carries a callbackURL to pull the data from with the user's token.
      if (typeof item.callbackURL === "string") {
        const token = await validToken(env, garmin, userId);
        if (!token) continue;
        const pulled = await getJson(item.callbackURL, token.accessToken);
        for (const p of Array.isArray(pulled) ? pulled.filter(isRecord) : []) {
          await mergeAndStore(env, userId, mapGarminActivity(p), Date.now());
        }
        continue;
      }
      await mergeAndStore(env, userId, mapGarminActivity(item), Date.now());
    }
  }
}

export const garmin: Provider = {
  id: "garmin",
  name: "Garmin Connect",
  capabilities: ["activities", "workouts", "webhooks"],
  pkce: true,

  configured: (env) => Boolean(env.GARMIN_CLIENT_ID && env.GARMIN_CLIENT_SECRET),

  authorizeUrl(env, state, redirectUri, challenge) {
    const q = new URLSearchParams({
      client_id: env.GARMIN_CLIENT_ID ?? "",
      response_type: "code",
      redirect_uri: redirectUri,
      state,
      code_challenge: challenge ?? "",
      code_challenge_method: "S256",
    });
    return `${AUTHORIZE_URL}?${q}`;
  },

  async exchange(env, code, redirectUri, verifier) {
    const body = await postForm(TOKEN_URL, {
      grant_type: "authorization_code",
      client_id: env.GARMIN_CLIENT_ID ?? "",
      client_secret: env.GARMIN_CLIENT_SECRET ?? "",
      code,
      code_verifier: verifier ?? "",
      redirect_uri: redirectUri,
    });
    if (typeof body.access_token !== "string") throw new HttpError("provider_error");
    const user = await getJson(`${WELLNESS}/user/id`, body.access_token);
    if (!isRecord(user) || user.userId === undefined) throw new HttpError("provider_error");
    return {
      accessToken: body.access_token,
      refreshToken: typeof body.refresh_token === "string" ? body.refresh_token : null,
      expiresAt: expiresAtFrom(body),
      athleteId: String(user.userId),
      athleteName: null,
    };
  },

  async refresh(env, token) {
    if (!token.refreshToken) throw new HttpError("provider_error");
    const body = await postForm(TOKEN_URL, {
      grant_type: "refresh_token",
      client_id: env.GARMIN_CLIENT_ID ?? "",
      client_secret: env.GARMIN_CLIENT_SECRET ?? "",
      refresh_token: token.refreshToken,
    });
    if (typeof body.access_token !== "string") throw new HttpError("provider_error");
    return {
      ...token,
      accessToken: body.access_token,
      refreshToken: typeof body.refresh_token === "string" ? body.refresh_token : token.refreshToken,
      expiresAt: expiresAtFrom(body),
    };
  },

  async deauthorize(_env, token) {
    const res = await fetch(`${WELLNESS}/user/registration`, {
      method: "DELETE",
      headers: { authorization: `Bearer ${token.accessToken}` },
    });
    if (!res.ok && res.status !== 404) throw new HttpError("provider_error");
  },

  /** Push-based: asks Garmin for a backfill (delivered later by webhook), returns nothing itself. */
  async fetchActivities(env, token, after, userId) {
    const now = Math.floor(Date.now() / 1000);
    const startS = Math.max(Math.floor(after), now - BACKFILL_WINDOW_S);
    const marker = `garmin-backfill:${userId}:${Math.floor(startS / 86400)}`;
    if (startS < now && !(await env.KV.get(marker))) {
      await env.KV.put(marker, "1", { expirationTtl: 86400 });
      const q = new URLSearchParams({ summaryStartTimeInSeconds: String(startS), summaryEndTimeInSeconds: String(now) });
      const res = await fetch(`${WELLNESS}/backfill/activities?${q}`, {
        headers: { authorization: `Bearer ${token.accessToken}` },
      });
      // 409 = this range was already requested; anything else is worth a log, not a failure.
      if (!res.ok && res.status !== 409) console.warn("garmin backfill", res.status);
    }
    return [];
  },

  async pushWorkouts(_env, token, workouts) {
    const results: WorkoutResult[] = [];
    for (const w of workouts) {
      try {
        const created = await postJson(WORKOUT_URL, token, garminWorkoutBody(w));
        const workoutId = isRecord(created) ? created.workoutId : undefined;
        if (workoutId === undefined) throw new HttpError("provider_error", "no workoutId");
        await postJson(SCHEDULE_URL, token, { workoutId, date: w.date });
        results.push({ id: w.id, externalId: String(workoutId), status: "sent", message: null });
      } catch (err) {
        results.push({ id: w.id, externalId: null, status: "failed", message: (err as Error).message });
      }
    }
    return results;
  },

  async webhook(request, env, waitUntil) {
    if (request.method !== "POST") throw new HttpError("not_found");
    let body: unknown;
    try {
      body = await request.json();
    } catch {
      throw new HttpError("bad_request");
    }
    if (isRecord(body)) waitUntil(handlePush(env, body).catch((err) => console.error("garmin webhook", err)));
    return json({ ok: true });
  },
};
