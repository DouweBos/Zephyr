import {
  type Activity,
  activityId,
  makeActivity,
  num,
  type PlannedWorkout,
  type Sport,
  type WorkoutResult,
  type WorkoutStep,
} from "../activity";
import type { Env } from "../env";
import { HttpError, isRecord } from "../http";
import { postForm } from "./oauth";
import type { CalendarWindow, Provider, TokenSet } from "./provider";

const AUTHORIZE_URL = "https://intervals.icu/oauth/authorize";
const TOKEN_URL = "https://intervals.icu/api/oauth/token";
const API = "https://intervals.icu/api/v1";
/** `0` is the athlete the token belongs to. */
const ATHLETE = `${API}/athlete/0`;
const SCOPE = "ACTIVITY:WRITE,CALENDAR:WRITE";
/** Zephyr's own uploads and events carry this, so imports skip them and calendar syncs only touch them. */
export const EXTERNAL_PREFIX = "zephyr:";
/** intervals.icu tokens don't expire and have no refresh token. */
const NEVER_MS = Date.UTC(9999, 0, 1);

const RIDES = new Set(["Ride", "GravelRide", "MountainBikeRide", "EBikeRide", "EMountainBikeRide", "TrackRide", "Velomobile"]);

export function intervalsSport(type: unknown): Sport {
  const t = String(type ?? "");
  if (t === "VirtualRide") return "virtualRide";
  if (RIDES.has(t)) return "ride";
  if (t === "WeightTraining") return "strength";
  return "other";
}

async function call(token: TokenSet, method: string, url: string, body?: BodyInit, contentType?: string): Promise<unknown> {
  const headers: Record<string, string> = { authorization: `Bearer ${token.accessToken}`, accept: "application/json" };
  if (contentType) headers["content-type"] = contentType;
  const res = await fetch(url, { method, headers, body });
  if (!res.ok) throw new HttpError("provider_error", `intervals ${method} ${new URL(url).pathname} ${res.status}`);
  const text = await res.text();
  return text ? JSON.parse(text) : null;
}

/** Summary only: intervals.icu serves no Strava-sourced data, and Zephyr's own uploads come home through sync. */
export function mapIntervalsActivity(raw: Record<string, unknown>): Activity | null {
  if (String(raw.source ?? "").toUpperCase() === "STRAVA") return null;
  if (String(raw.external_id ?? "").startsWith(EXTERNAL_PREFIX)) return null;
  const start = Date.parse(String(raw.start_date ?? ""));
  if (raw.id === undefined || !Number.isFinite(start)) return null;
  const externalId = String(raw.id);
  const joules = num(raw.icu_joules);
  return makeActivity({
    id: activityId("intervals", externalId),
    source: "intervals",
    externalId,
    name: String(raw.name ?? "Ride"),
    sport: intervalsSport(raw.type),
    startDate: new Date(start).toISOString(),
    durationSec: num(raw.elapsed_time) ?? num(raw.moving_time) ?? 0,
    movingSec: num(raw.moving_time),
    distanceM: num(raw.distance),
    elevationM: num(raw.total_elevation_gain),
    avgPower: num(raw.icu_average_watts),
    normalizedPower: num(raw.icu_weighted_avg_watts),
    avgHeartRate: num(raw.average_heartrate),
    maxHeartRate: num(raw.max_heartrate),
    avgCadence: num(raw.average_cadence),
    kilojoules: joules !== null ? Math.round(joules / 1000) : null,
  });
}

/** `1h`, `10m`, `45s`, `1m30s`: the durations intervals.icu's workout text reads. */
export function duration(sec: number): string {
  const s = Math.max(1, Math.round(sec));
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  const r = s % 60;
  return `${h ? `${h}h` : ""}${m ? `${m}m` : ""}${r ? `${r}s` : ""}`;
}

function stepLine(s: WorkoutStep): string {
  const cadence = s.cadence !== null ? ` ${Math.round(s.cadence)}rpm` : "";
  const low = Math.round(s.targetWattsLow);
  const high = Math.round(s.targetWattsHigh);
  // 0 W is the open target (all-out efforts, free riding): a label and no power.
  if (high === 0) return `- Free ride ${duration(s.durationSec)}${cadence}`;
  // Ramps as Zwift rides them: warmups climb, cooldowns ease off; other steps hold the middle of their range.
  if (s.kind === "warmup" && low !== high) return `- ${duration(s.durationSec)} ramp ${low}-${high}w${cadence}`;
  if (s.kind === "cooldown" && low !== high) return `- ${duration(s.durationSec)} ramp ${high}-${low}w${cadence}`;
  return `- ${duration(s.durationSec)} ${Math.round((low + high) / 2)}w${cadence}`;
}

const SECTION: Record<WorkoutStep["kind"], string> = {
  warmup: "Warmup",
  cooldown: "Cooldown",
  active: "Main set",
  recovery: "Main set",
  rest: "Main set",
};

/** intervals.icu's workout text in absolute watts, so it rides at Zephyr's eFTP whatever FTP intervals.icu holds. */
export function workoutText(w: PlannedWorkout): string {
  const lines: string[] = [];
  let section: string | null = null;
  for (const s of w.steps) {
    if (SECTION[s.kind] !== section) {
      section = SECTION[s.kind];
      if (lines.length) lines.push("");
      lines.push(section);
    }
    lines.push(stepLine(s));
  }
  return lines.join("\n");
}

export function eventBody(w: PlannedWorkout): Record<string, unknown> {
  const text = workoutText(w);
  return {
    category: "WORKOUT",
    start_date_local: `${w.date}T00:00:00`,
    type: "Ride",
    name: w.name.slice(0, 120),
    description: w.description ? `${w.description}\n\n${text}` : text,
    moving_time: Math.round(w.steps.reduce((a, s) => a + s.durationSec, 0)),
    external_id: `${EXTERNAL_PREFIX}${w.id}`,
  };
}

/** Upserts by external id, so sending the same session twice updates its one event. */
async function upsertEvents(token: TokenSet, workouts: PlannedWorkout[]): Promise<WorkoutResult[]> {
  if (workouts.length === 0) return [];
  try {
    const q = new URLSearchParams({ upsert: "true", upsertOnUid: "false", updatePlanApplied: "false" });
    const created = await call(token, "POST", `${ATHLETE}/events/bulk?${q}`, JSON.stringify(workouts.map(eventBody)), "application/json");
    const byExternal = new Map<string, string>();
    for (const e of Array.isArray(created) ? created.filter(isRecord) : []) {
      if (typeof e.external_id === "string" && e.id !== undefined) byExternal.set(e.external_id, String(e.id));
    }
    return workouts.map((w) => {
      const id = byExternal.get(`${EXTERNAL_PREFIX}${w.id}`);
      return id
        ? { id: w.id, externalId: id, status: "sent" as const, message: null }
        : { id: w.id, externalId: null, status: "failed" as const, message: "not in intervals.icu's reply" };
    });
  } catch (err) {
    return workouts.map((w) => ({ id: w.id, externalId: null, status: "failed" as const, message: (err as Error).message }));
  }
}

export const intervals: Provider = {
  id: "intervals",
  name: "intervals.icu",
  capabilities: ["activities", "workouts", "uploads", "calendar"],
  pkce: true,

  configured: (env) => Boolean(env.INTERVALS_CLIENT_ID && env.INTERVALS_CLIENT_SECRET),

  authorizeUrl(env, state, redirectUri, challenge) {
    const q = new URLSearchParams({
      client_id: env.INTERVALS_CLIENT_ID ?? "",
      redirect_uri: redirectUri,
      scope: SCOPE,
      state,
      code_challenge: challenge ?? "",
      code_challenge_method: "S256",
    });
    return `${AUTHORIZE_URL}?${q}`;
  },

  async exchange(env, code, redirectUri, verifier) {
    const body = await postForm(TOKEN_URL, {
      client_id: env.INTERVALS_CLIENT_ID ?? "",
      client_secret: env.INTERVALS_CLIENT_SECRET ?? "",
      code,
      code_verifier: verifier ?? "",
      redirect_uri: redirectUri,
    });
    const athlete = isRecord(body.athlete) ? body.athlete : null;
    if (typeof body.access_token !== "string" || !athlete || athlete.id === undefined) throw new HttpError("provider_error");
    return {
      accessToken: body.access_token,
      refreshToken: null,
      expiresAt: NEVER_MS,
      athleteId: String(athlete.id),
      athleteName: typeof athlete.name === "string" && athlete.name ? athlete.name : null,
    };
  },

  /** Never due: tokens don't expire. A revoked one fails its next call and the rider reconnects. */
  async refresh() {
    throw new HttpError("provider_error", "intervals.icu tokens can't be refreshed");
  },

  async deauthorize(_env, token) {
    const res = await fetch(`${API}/disconnect-app`, { method: "DELETE", headers: { authorization: `Bearer ${token.accessToken}` } });
    if (!res.ok && res.status !== 401 && res.status !== 404) throw new HttpError("provider_error");
  },

  async fetchActivities(_env, token, after) {
    const oldest = new Date(Math.floor(after) * 1000).toISOString().slice(0, 10);
    const raw = await call(token, "GET", `${ATHLETE}/activities?${new URLSearchParams({ oldest })}`);
    return (Array.isArray(raw) ? raw.filter(isRecord) : []).map(mapIntervalsActivity).filter((a): a is Activity => a !== null);
  },

  pushWorkouts: async (_env, token, workouts) => upsertEvents(token, workouts),

  /** Makes Zephyr's events in the window exactly `workouts`: upserts them, deletes Zephyr's others, leaves the rider's own. */
  async syncCalendar(_env, token, window: CalendarWindow, workouts) {
    const results = await upsertEvents(token, workouts);
    const wanted = new Set(workouts.map((w) => `${EXTERNAL_PREFIX}${w.id}`));
    const q = new URLSearchParams({ oldest: window.from, newest: window.to, category: "WORKOUT" });
    const listed = await call(token, "GET", `${ATHLETE}/events?${q}`);
    const stale = (Array.isArray(listed) ? listed.filter(isRecord) : [])
      .map((e) => e.external_id)
      .filter((id): id is string => typeof id === "string" && id.startsWith(EXTERNAL_PREFIX) && !wanted.has(id));
    if (stale.length) {
      await call(token, "PUT", `${ATHLETE}/events/bulk-delete`, JSON.stringify(stale.map((external_id) => ({ external_id }))), "application/json");
    }
    return { results, removed: stale.length };
  },

  /** intervals.icu dedupes by file hash (200 for a duplicate), so a retried upload never doubles a ride. */
  async uploadRide(_env, token, activityId, file, format = "fit", name) {
    const form = new FormData();
    form.append("file", new Blob([file], { type: "application/octet-stream" }), `${activityId}.${format}`);
    const q = new URLSearchParams({ external_id: `${EXTERNAL_PREFIX}${activityId}`, device_name: "Zephyr", ...(name ? { name } : {}) });
    const res = await fetch(`${ATHLETE}/activities?${q}`, {
      method: "POST",
      headers: { authorization: `Bearer ${token.accessToken}`, accept: "application/json" },
      body: form,
    });
    if (res.ok) {
      const body = (await res.json().catch(() => null)) as unknown;
      return { externalId: isRecord(body) && body.id !== undefined ? String(body.id) : null, permanent: false };
    }
    // A file it won't take, or a revoked token, never succeeds on retry; a rate limit or an outage might.
    const permanent = [400, 401, 403, 415, 422].includes(res.status);
    if (permanent) return { externalId: null, permanent: true };
    throw new HttpError("provider_error", `intervals upload ${res.status}`);
  },
};
