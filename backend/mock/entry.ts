// Zephyr's backend inside the apps' mock (`-ZephyrMock YES`): the Worker's own routes, engine, SQL and rider lock,
// on sql.js and in-memory bindings, run in JavaScriptCore with no network. Auth is the one thing it skips: the mock
// names the rider. Built by `npm run build:mock` into zephyr-mock-backend.js, which the apps read from the repository.
/* eslint-disable @typescript-eslint/no-explicit-any */
import { installPolyfills } from "./polyfills";

const log = (level: string, text: string) => (globalThis as any).zephyrLog?.(level, text);
installPolyfills(log);

import initSqlJs from "sql.js/dist/sql-asm-memory-growth.js";
import { type Activity, aeolia, segmentAllOut, type AthleteProfile, bundledLibrary, segmentCourse, defaultProfile, servedCatalog, extendPlan, type HourlyForecast, replan, restoreWeeks, type TrainingPlan, type TrainingWeek, updatePlan } from "@zephyr/engine";
import m1 from "../migrations/0001_init.sql";
import m2 from "../migrations/0002_custom_workouts.sql";
import m3 from "../migrations/0003_imported_routes.sql";
import m4 from "../migrations/0004_planning.sql";
import m5 from "../migrations/0005_plan_state.sql";
import m6 from "../migrations/0006_retire_sync.sql";
import m7 from "../migrations/0007_delivery.sql";
import m8 from "../migrations/0008_event_signups.sql";
import m9 from "../migrations/0009_revision_plans.sql";
import m10 from "../migrations/0010_challenge_signups.sql";
import m11 from "../migrations/0011_garage.sql";
import m12 from "../migrations/0012_segment_bests.sql";
import type { Ctx } from "../src/context";
import type { Env } from "../src/env";
import { errorResponse, HttpError } from "../src/http";
import { derive, engineContext, fieldWrite, loadRider, PROFILE_KEYS, revisionWrites } from "../src/planning/state";
import { riderName, segmentBestWrites } from "../src/segments";
import { RiderLock } from "../src/riderLock";
import { ROUTES } from "../src/router";
import { sqlD1 } from "./d1";
import { connectMock, installMockProviders, MOCK_TOKEN_KEY, providerLog, waitingRides } from "./providers";

installMockProviders();

const MIGRATIONS = [m1, m2, m3, m4, m5, m6, m7, m8, m9, m10, m11, m12];

const MOCK_PLACES = [
  { name: "Utrecht", region: "Utrecht", country: "Netherlands", latitude: 52.1, longitude: 5.1 },
  { name: "Huy", region: "Wallonia", country: "Belgium", latitude: 50.5, longitude: 5.2 },
  { name: "Girona", region: "Catalonia", country: "Spain", latitude: 42, longitude: 2.8 },
  { name: "Oudenaarde", region: "Flanders", country: "Belgium", latitude: 50.8, longitude: 3.6 },
];

class MemoryKV {
  constructor(readonly data = new Map<string, string>()) {}
  async get(key: string, type?: string) {
    const v = this.data.get(key);
    return v === undefined ? null : type === "json" ? JSON.parse(v) : v;
  }
  async put(key: string, value: string) {
    this.data.set(key, value);
  }
  async delete(key: string) {
    this.data.delete(key);
  }
}

/** Open-Meteo's answer for the fixture forecast, so weather swaps show as they would live. */
function openMeteo(forecast: HourlyForecast[]) {
  const code = (h: HourlyForecast) => (h.precipitationChance > 0.5 ? 63 : h.symbol.includes("sun") ? 1 : 3);
  return {
    hourly: {
      time: forecast.map((h) => h.date.slice(0, 16)),
      temperature_2m: forecast.map((h) => h.temperatureC),
      precipitation_probability: forecast.map((h) => h.precipitationChance * 100),
      precipitation: forecast.map((h) => h.precipitationMM),
      wind_speed_10m: forecast.map((h) => h.windSpeedKph),
      wind_gusts_10m: forecast.map((h) => h.windGustKph),
      weather_code: forecast.map(code),
    },
  };
}

let SQL: any;
let forecast: HourlyForecast[] = [];
let clock: number | undefined;
const backends = new Map<number, Env>();
let nextId = 1;

// The rider lock stamps writes with Date.now(); the mock's clock is the app's.
const realNow = Date.now;
Date.now = () => clock ?? realNow();

(globalThis as any).fetch = async (input: string) => {
  if (String(input).startsWith("https://api.open-meteo.com/")) return new Response(JSON.stringify(openMeteo(forecast)), { status: 200 });
  throw new Error(`the mock has no network: ${input}`);
};

// Seeded databases (and KV, which holds provider tokens) by name, so each mock session after the first copies its rider
// instead of planning their history again.
const templates = new Map<string, { db: Uint8Array; kv: Map<string, string> }>();

function makeEnv(from?: { db: Uint8Array; kv: Map<string, string> }): Env {
  const env = {
    DB: sqlD1(SQL, MIGRATIONS, from?.db),
    KV: new MemoryKV(new Map(from?.kv)),
    CLERK_PUBLISHABLE_KEY: "",
    TOKEN_ENCRYPTION_KEY: MOCK_TOKEN_KEY,
  } as unknown as Env;
  const locks = new Map<string, RiderLock>();
  env.RIDER_LOCK = {
    idFromName: (name: string) => name,
    get: (id: string) => ({
      fetch: (url: string, init: any) => {
        let lock = locks.get(id);
        if (!lock) locks.set(id, (lock = new RiderLock({} as DurableObjectState, env)));
        return lock.fetch(new Request(url, init));
      },
    }),
  } as unknown as DurableObjectNamespace;
  return env;
}

interface SeedRider {
  userId: string;
  profile: AthleteProfile;
  onboarded: boolean;
  activities: Activity[];
  timeZone: string;
  trainingArea?: { latitude: number; longitude: number };
  /** Weeks of past plan, reconciled with the rides, as a rider who has used Zephyr a while has. */
  historyWeeks: number;
  /** Providers already connected, as if the rider had signed in to them. */
  connections?: string[];
  /** Rides waiting on a provider for the first import. */
  providerRides?: Record<string, Activity[]>;
}

/** A fixture rider as if they'd used Zephyr: their profile, rides and a plan reconciled week by week with them. */
async function seed(env: Env, given: SeedRider, nowMs: number) {
  const db = env.DB;
  const ctx = engineContext(given.timeZone, nowMs);
  const r = { ...given, profile: defaultProfile(ctx, given.profile) };
  await db.prepare("INSERT INTO users (id, created_at) VALUES (?, ?) ON CONFLICT(id) DO NOTHING").bind(r.userId, nowMs).run();
  const writes = [
    fieldWrite(env, r.userId, "timeZone", r.timeZone, nowMs),
    ...(r.onboarded ? [fieldWrite(env, r.userId, "onboarded", true, nowMs)] : []),
    ...(r.trainingArea ? [fieldWrite(env, r.userId, "trainingArea", r.trainingArea, nowMs)] : []),
    ...Object.entries(r.profile)
      .filter(([k]) => PROFILE_KEYS.has(k) && !["checkIns", "soreness", "health", "updatedAt"].includes(k))
      .map(([k, v]) => fieldWrite(env, r.userId, k, v, nowMs)),
    ...r.activities.map((a) =>
      db.prepare("INSERT INTO activities (user_id, id, started_at, source, summary, updated_at) VALUES (?, ?, ?, ?, ?, ?)")
        .bind(r.userId, a.id, a.startDate, a.source, JSON.stringify(a), nowMs),
    ),
  ];
  for (const [day, feeling] of Object.entries(r.profile.checkIns ?? {})) {
    writes.push(db.prepare("INSERT INTO checkins (user_id, day, answers, updated_at) VALUES (?, ?, ?, ?)")
      .bind(r.userId, day, JSON.stringify({ feeling, soreness: r.profile.soreness?.[day] }), nowMs));
  }
  await db.batch(writes);
  for (const provider of r.connections ?? []) await connectMock(env, provider, r.userId, nowMs);
  for (const [provider, rides] of Object.entries(r.providerRides ?? {})) await waitingRides(env, provider, r.userId, rides);
  if (!r.onboarded) return;
  const cal = ctx.cal;
  const first = cal.addDays(cal.startOfWeek(ctx.now), -7 * r.historyWeeks);
  let plan: TrainingPlan | undefined;
  for (let offset = 0; offset < r.historyWeeks; offset++) {
    const start = cal.addDays(first, 7 * offset);
    const next = cal.addDays(start, 7);
    let extended = extendPlan(ctx, plan, r.profile, 60, start);
    const week = extended.weeks.find((w) => w.start <= start && cal.addDays(w.start, 7) > start);
    if (week) extended = updatePlan(ctx, extended, replan(ctx, week, r.activities, next, r.profile).week);
    plan = extended;
  }
  plan ??= extendPlan(ctx, undefined, r.profile, 60, ctx.now);
  const rider = { userId: r.userId, ctx, revision: 0 } as any;
  await db.batch(revisionWrites(env, rider, plan, "fixture history", nowMs).statements);
  // As the apps' store did on launch: extend to today and reconcile this week with what was ridden.
  await route(env, { method: "POST", path: "/api/plan/ops", userId: r.userId, now: nowMs,
    body: JSON.stringify({ opId: "fixture-refresh", baseRevision: 1, op: { kind: "replanFromRides" } }) });
  await seedSegmentBests(env, r.userId, nowMs);
}

/** A best on every segment, as if the rider had ridden each all out a little under their FTP, so ghosts show in the mock. */
async function seedSegmentBests(env: Env, userId: string, nowMs: number) {
  const rider = await loadRider(env, userId, nowMs);
  const ftp = derive(rider).ftp * 0.92;
  const kg = rider.state.profile.weightKg;
  const efforts = aeolia.segmentIDs.flatMap((id) => {
    const course = segmentCourse(id);
    if (!course) return [];
    const { seconds, trace } = segmentAllOut(course, ftp, kg);
    return [{ segmentID: id, seconds, trace, erg: false }];
  });
  const ride = { id: "fixture-segment-bests", startDate: new Date(nowMs - 14 * 86_400_000).toISOString(), segmentEfforts: efforts } as unknown as Activity;
  await env.DB.batch(segmentBestWrites(env, userId, riderName(rider.state.profile.name), [ride], nowMs));
}

interface MockRequest {
  method: string;
  path: string;
  body?: string;
  /** A file that isn't UTF-8 text (a FIT), base64. */
  bodyBase64?: string;
  userId: string;
  now?: number;
}

function requestBody(req: MockRequest): BodyInit | undefined {
  if (req.bodyBase64 === undefined) return req.body;
  const bytes = atob(req.bodyBase64);
  return Uint8Array.from(bytes, (c) => c.charCodeAt(0));
}

async function route(env: Env, req: MockRequest): Promise<{ status: number; body: string }> {
  const now = req.now ?? realNow();
  clock = now;
  const url = new URL(`https://zephyr.mock${req.path}`);
  let res: Response;
  try {
    // Connecting skips the provider's sign-in: the rider is connected at once and the app handed its callback.
    const authorizing = req.method === "POST" ? /^\/api\/providers\/([a-z]+)\/authorize$/.exec(url.pathname) : null;
    if (authorizing) {
      await connectMock(env, authorizing[1]!, req.userId, now);
      return { status: 200, body: JSON.stringify({ url: `zephyr://connections/${authorizing[1]}?status=connected` }) };
    }
    // Place search answers a few towns without Open-Meteo, so onboarding's area step works offline.
    if (req.method === "GET" && url.pathname === "/api/places") {
      const q = (url.searchParams.get("q") ?? "").trim().toLowerCase();
      const places = q.length < 2 ? [] : MOCK_PLACES.filter((p) => p.name.toLowerCase().includes(q));
      return { status: 200, body: JSON.stringify({ places }) };
    }
    const found = ROUTES.find((r) => r.pattern.test(url.pathname) && r.method === req.method);
    if (!found) throw new HttpError("not_found");
    const request = new Request(url.toString(), { method: req.method, headers: { "content-type": "application/json" }, body: requestBody(req) });
    const ctx: Ctx = { request, env, url, now, waitUntil: () => {}, userId: req.userId, params: (url.pathname.match(found.pattern) ?? []).slice(1) };
    await env.DB.prepare("INSERT INTO users (id, created_at) VALUES (?, ?) ON CONFLICT(id) DO NOTHING").bind(req.userId, now).run();
    res = await found.handler(ctx);
  } catch (err) {
    if (!(err instanceof HttpError)) log("error", `mock backend: ${err instanceof Error ? `${err.message}\n${err.stack}` : String(err)}`);
    res = errorResponse(err instanceof HttpError ? err : new HttpError("internal"));
  }
  return { status: res.status, body: await res.text() };
}

type Done = (result: string) => void;

/** One JSON call from Swift: `{op: "start" | "create" | "seed" | "save" | "request" | "putWeeks" | "providerLog" | "catalog" | "drop", …}`, answered through `done` as JSON. */
async function call(json: string): Promise<unknown> {
  const msg = JSON.parse(json);
  switch (msg.op) {
    case "start":
      SQL ??= await (initSqlJs as any)();
      forecast = msg.forecast ?? [];
      return { ok: true };
    case "create": {
      // `template`: start from that seeded database when there is one; `seeded` says whether it was.
      const from = msg.template ? templates.get(msg.template) : undefined;
      const id = nextId++;
      backends.set(id, makeEnv(from));
      return { id, seeded: from !== undefined };
    }
    case "save": {
      const env = backends.get(msg.id)!;
      templates.set(msg.template, { db: (env.DB as unknown as { export(): Uint8Array }).export(), kv: new Map((env.KV as unknown as MemoryKV).data) });
      return { ok: true };
    }
    case "providerLog":
      return { log: await providerLog(backends.get(msg.id)!) };
    case "seed":
      await seed(backends.get(msg.id)!, msg.rider, msg.now ?? realNow());
      return { ok: true };
    case "request":
      return route(backends.get(msg.id)!, msg.request);
    case "catalog":
      // The served catalog, before any rider exists: the app's library and previews load it at once.
      return { body: JSON.stringify(servedCatalog(bundledLibrary())) };
    case "putWeeks": {
      // Tests only: weeks put straight into the rider's plan as a new revision, for plans no op makes.
      const env = backends.get(msg.id)!;
      const rider = await loadRider(env, msg.userId, msg.now ?? realNow());
      const plan = restoreWeeks(rider.ctx, rider.state, msg.weeks as TrainingWeek[]).plan;
      await env.DB.batch(revisionWrites(env, rider, plan, "test weeks", msg.now ?? realNow()).statements);
      return { ok: true };
    }
    case "drop":
      // Every database lives in sql.js's one heap: a session's goes when the session does.
      (backends.get(msg.id)?.DB as unknown as { close(): void } | undefined)?.close();
      backends.delete(msg.id);
      return { ok: true };
    default:
      throw new Error(`unknown op ${msg.op}`);
  }
}

(globalThis as any).ZephyrMockBackend = {
  call(json: string, done: Done) {
    call(json).then(
      (r) => done(JSON.stringify(r)),
      (err) => done(JSON.stringify({ error: err instanceof Error ? `${err.message}\n${err.stack}` : String(err) })),
    );
  },
};
