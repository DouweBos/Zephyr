import { afterEach, describe, expect, it, vi } from "vitest";
import { garminWorkoutBody } from "../src/providers/garmin";
import { getTokens, putTokens } from "../src/providers/tokens";
import { jsonReply, mockFetch } from "./fetch";
import { makeService, type Service } from "./helpers";
import { rawDb } from "./d1";

afterEach(() => vi.unstubAllGlobals());

const STRAVA_TOKEN = {
  token_type: "Bearer",
  access_token: "at-1",
  refresh_token: "rt-1",
  expires_at: Math.floor(Date.now() / 1000) + 21600,
  athlete: { id: 4242, firstname: "Annemiek", lastname: "Rider" },
};

async function connectStrava(svc: Service, user = "user_1") {
  mockFetch({ "POST https://www.strava.com/oauth/token": jsonReply(STRAVA_TOKEN) });
  const auth = await svc.call("POST", "/api/providers/strava/authorize", { token: svc.token(user) });
  const state = new URL(auth.json.url).searchParams.get("state")!;
  return svc.call("GET", `/api/oauth/strava/callback?code=abc&state=${state}&scope=read,activity:read_all`);
}

describe("provider OAuth flow", () => {
  it("authorize → callback stores tokens, links the athlete and redirects to the app", async () => {
    const svc = makeService();
    const auth = await svc.call("POST", "/api/providers/strava/authorize", { token: svc.token() });
    expect(auth.status).toBe(200);
    const url = new URL(auth.json.url);
    expect(url.origin + url.pathname).toBe("https://www.strava.com/oauth/authorize");
    expect(url.searchParams.get("scope")).toBe("read,activity:read_all,activity:write");
    expect(url.searchParams.get("redirect_uri")).toBe("http://localhost:8787/api/oauth/strava/callback");
    const state = url.searchParams.get("state")!;
    const stored = svc.kv.data.get(`oauth-state:${state}`)!;
    expect(stored.ttl).toBe(600);
    expect(JSON.parse(stored.value)).toEqual({ userId: "user_1", provider: "strava" });

    const { seen } = mockFetch({ "POST https://www.strava.com/oauth/token": jsonReply(STRAVA_TOKEN) });
    const cb = await svc.call("GET", `/api/oauth/strava/callback?code=abc&state=${state}`);
    expect(cb.status).toBe(302);
    expect(cb.headers.get("location")).toBe("zephyr://connections/strava?status=connected");
    const form = new URLSearchParams(seen[0].body);
    expect(form.get("grant_type")).toBe("authorization_code");
    expect(form.get("code")).toBe("abc");
    expect(form.get("client_secret")).toBe("strava-secret");

    expect(svc.kv.data.get("tokens:strava:user_1")!.value).not.toContain("at-1");
    const tokens = (await getTokens(svc.env, "strava", "user_1"))!;
    expect(tokens).toMatchObject({ accessToken: "at-1", refreshToken: "rt-1", athleteId: "4242", athleteName: "Annemiek Rider" });
    expect(tokens.expiresAt).toBe(STRAVA_TOKEN.expires_at * 1000);
    expect(svc.kv.data.has(`oauth-state:${state}`)).toBe(false);

    const list = await svc.call("GET", "/api/providers", { token: svc.token() });
    expect(list.json[0]).toMatchObject({ id: "strava", connected: true, athleteName: "Annemiek Rider" });
    expect(list.json[1]).toEqual({ id: "garmin", connected: false, athleteName: null, connectedAt: null });

    // State is single-use.
    const replay = await svc.call("GET", `/api/oauth/strava/callback?code=abc&state=${state}`);
    expect(replay.headers.get("location")).toBe("zephyr://connections/strava?status=error&reason=invalid_state");
  });

  it("returns a connect started from the web to /app/connections on its own origin, declined or connected", async () => {
    const svc = makeService();
    const start = async () => {
      const auth = await svc.call("POST", "/api/providers/strava/authorize", { token: svc.token(), body: { client: "web" } });
      const state = new URL(auth.json.url).searchParams.get("state")!;
      expect(JSON.parse(svc.kv.data.get(`oauth-state:${state}`)!.value).returnTo).toBe("http://localhost:8787/app/connections");
      return state;
    };
    const declined = await svc.call("GET", `/api/oauth/strava/callback?error=access_denied&state=${await start()}`);
    expect(declined.headers.get("location")).toBe("http://localhost:8787/app/connections?status=error&reason=access_denied&provider=strava");

    mockFetch({ "POST https://www.strava.com/oauth/token": jsonReply(STRAVA_TOKEN) });
    const cb = await svc.call("GET", `/api/oauth/strava/callback?code=abc&state=${await start()}`);
    expect(cb.headers.get("location")).toBe("http://localhost:8787/app/connections?status=connected&provider=strava");

    // An unknown state can't name a return, so it falls back to the apps' scheme.
    const forged = await svc.call("GET", "/api/oauth/strava/callback?code=abc&state=forged");
    expect(forged.headers.get("location")).toBe("zephyr://connections/strava?status=error&reason=invalid_state");
    const bad = await svc.call("POST", "/api/providers/strava/authorize", { token: svc.token(), body: { client: "https://evil.example" } });
    expect(bad.status).toBe(400);
  });

  it("redirects with access_denied when the user declines", async () => {
    const svc = makeService();
    const cb = await svc.call("GET", "/api/oauth/strava/callback?error=access_denied&state=x");
    expect(cb.headers.get("location")).toBe("zephyr://connections/strava?status=error&reason=access_denied");
  });

  it("uses PKCE S256 for Garmin and passes the verifier on exchange", async () => {
    const svc = makeService();
    const auth = await svc.call("POST", "/api/providers/garmin/authorize", { token: svc.token() });
    const url = new URL(auth.json.url);
    expect(url.searchParams.get("code_challenge_method")).toBe("S256");
    const state = url.searchParams.get("state")!;
    const { verifier } = JSON.parse(svc.kv.data.get(`oauth-state:${state}`)!.value);
    const { createHash } = await import("node:crypto");
    expect(url.searchParams.get("code_challenge")).toBe(createHash("sha256").update(verifier).digest("base64url"));

    const { seen } = mockFetch({
      "POST https://diauth.garmin.com/di-oauth2-service/oauth/token": jsonReply({ access_token: "g-at", refresh_token: "g-rt", expires_in: 86400 }),
      "GET https://apis.garmin.com/wellness-api/rest/user/id": jsonReply({ userId: "garmin-user-1" }),
    });
    const cb = await svc.call("GET", `/api/oauth/garmin/callback?code=c&state=${state}`);
    expect(cb.headers.get("location")).toBe("zephyr://connections/garmin?status=connected");
    expect(new URLSearchParams(seen[0].body).get("code_verifier")).toBe(verifier);
    expect(rawDb(svc.env.DB).prepare("SELECT external_user_id FROM provider_links WHERE provider='garmin'").get()).toEqual({
      external_user_id: "garmin-user-1",
    });
  });

  it("disconnect deauthorizes and drops tokens and links", async () => {
    const svc = makeService();
    await connectStrava(svc);
    const { seen } = mockFetch({ "POST https://www.strava.com/oauth/deauthorize": jsonReply({}) });
    const res = await svc.call("DELETE", "/api/providers/strava", { token: svc.token() });
    expect(res.json).toEqual({ ok: true });
    expect(seen).toHaveLength(1);
    expect(svc.kv.data.has("tokens:strava:user_1")).toBe(false);
    expect(rawDb(svc.env.DB).prepare("SELECT COUNT(*) AS n FROM provider_links").get()).toEqual({ n: 0 });
  });

  it("refreshes an expired token before pulling activities", async () => {
    const svc = makeService();
    await connectStrava(svc);
    const stored = (await getTokens(svc.env, "strava", "user_1"))!;
    await putTokens(svc.env, "strava", "user_1", { ...stored, expiresAt: Date.now() - 1000 });
    const { seen } = mockFetch({
      "POST https://www.strava.com/oauth/token": jsonReply({ ...STRAVA_TOKEN, access_token: "at-2", athlete: undefined }),
      "GET https://www.strava.com/api/v3/athlete/activities": jsonReply([
        { id: 1, name: "Run", sport_type: "Run", start_date: "2026-12-20T08:00:00Z", elapsed_time: 1800 },
      ]),
    });
    const res = await svc.call("GET", "/api/providers/strava/activities?after=0", { token: svc.token() });
    expect(res.status).toBe(200);
    expect(res.json.activities[0]).toMatchObject({ id: "strava-1", sport: "other", streams: null });
    expect(seen[1].headers.get("authorization")).toBe("Bearer at-2");
    expect((await getTokens(svc.env, "strava", "user_1"))!.athleteName).toBe("Annemiek Rider");
  });

  it("404s activities for an unconnected provider and unknown providers", async () => {
    const svc = makeService();
    expect((await svc.call("GET", "/api/providers/strava/activities", { token: svc.token() })).status).toBe(404);
    expect((await svc.call("POST", "/api/providers/peloton/authorize", { token: svc.token() })).status).toBe(404);
  });
});

describe("Strava webhooks", () => {
  it("answers the subscription challenge only with the right verify token", async () => {
    const svc = makeService();
    const ok = await svc.call("GET", "/api/webhooks/strava?hub.mode=subscribe&hub.verify_token=verify-me&hub.challenge=15f7d1a91c1f40f8a748fd134752feb3");
    expect(ok.status).toBe(200);
    expect(ok.json).toEqual({ "hub.challenge": "15f7d1a91c1f40f8a748fd134752feb3" });
    const bad = await svc.call("GET", "/api/webhooks/strava?hub.mode=subscribe&hub.verify_token=wrong&hub.challenge=x");
    expect(bad.status).toBe(401);
  });

  it("maps a created activity with streams and laps into provider_activities", async () => {
    const svc = makeService();
    await connectStrava(svc);
    mockFetch({
      "GET https://www.strava.com/api/v3/activities/987": jsonReply({
        id: 987,
        name: "Zwift - Watopia",
        type: "VirtualRide",
        sport_type: "VirtualRide",
        start_date: "2026-12-22T17:00:00Z",
        elapsed_time: 3700,
        moving_time: 3600,
        distance: 35000.5,
        total_elevation_gain: 210,
        average_watts: 215.4,
        weighted_average_watts: 231,
        average_heartrate: 141.2,
        max_heartrate: 172,
        average_cadence: 88,
        kilojoules: 775.4,
        laps: [
          { start_date: "2026-12-22T17:00:00Z", elapsed_time: 600, average_watts: 150, average_heartrate: 120 },
          { start_date: "2026-12-22T17:10:00Z", elapsed_time: 3100, average_watts: 230 },
        ],
      }),
      "GET https://www.strava.com/api/v3/activities/987/streams": jsonReply({
        time: { data: [0, 1, 2] },
        watts: { data: [200, 210, null] },
        heartrate: { data: [130, 131, 132] },
        cadence: { data: [85, 86, 87] },
        distance: { data: [0, 8, 16] },
        altitude: { data: [12, 12.5, 13] },
      }),
    });
    const res = await svc.call("POST", "/api/webhooks/strava", {
      body: { object_type: "activity", object_id: 987, aspect_type: "create", owner_id: 4242, subscription_id: 1, event_time: 1 },
    });
    expect(res.status).toBe(200);
    await svc.settle();
    const row = rawDb(svc.env.DB).prepare("SELECT payload FROM provider_activities").get() as { payload: string };
    expect(JSON.parse(row.payload)).toEqual({
      id: "strava-987",
      source: "strava",
      externalId: "987",
      name: "Zwift - Watopia",
      sport: "virtualRide",
      startDate: "2026-12-22T17:00:00.000Z",
      durationSec: 3700,
      movingSec: 3600,
      distanceM: 35000.5,
      elevationM: 210,
      avgPower: 215.4,
      normalizedPower: 231,
      avgHeartRate: 141.2,
      maxHeartRate: 172,
      avgCadence: 88,
      kilojoules: 775.4,
      streams: { time: [0, 1, 2], power: [200, 210, 0], heartRate: [130, 131, 132], cadence: [85, 86, 87], latlng: null,
        distance: [0, 8, 16], altitude: [12, 12.5, 13] },
      laps: [
        { startSec: 0, durationSec: 600, avgPower: 150, avgHeartRate: 120 },
        { startSec: 600, durationSec: 3100, avgPower: 230, avgHeartRate: null },
      ],
    });
  });

  it("deletes on activity delete and disconnects on athlete deauthorize", async () => {
    const svc = makeService();
    await connectStrava(svc);
    const db = rawDb(svc.env.DB);
    db.prepare("INSERT INTO provider_activities VALUES ('user_1','strava','5','{}',1)").run();
    await svc.call("POST", "/api/webhooks/strava", { body: { object_type: "activity", object_id: 5, aspect_type: "delete", owner_id: 4242 } });
    await svc.settle();
    expect(db.prepare("SELECT COUNT(*) AS n FROM provider_activities").get()).toEqual({ n: 0 });
    await svc.call("POST", "/api/webhooks/strava", {
      body: { object_type: "athlete", object_id: 4242, aspect_type: "update", owner_id: 4242, updates: { authorized: "false" } },
    });
    await svc.settle();
    expect(svc.kv.data.has("tokens:strava:user_1")).toBe(false);
    expect(db.prepare("SELECT COUNT(*) AS n FROM provider_links").get()).toEqual({ n: 0 });
  });
});

describe("Garmin", () => {
  const workout = {
    id: "w-1",
    date: "2026-12-28",
    name: "Sweet spot 3x12",
    description: "Three by twelve at 90%",
    ftp: 280,
    steps: [
      { kind: "warmup", durationSec: 600, targetWattsLow: 140, targetWattsHigh: 196, cadence: null },
      { kind: "active", durationSec: 720, targetWattsLow: 246, targetWattsHigh: 258, cadence: 90 },
      { kind: "rest", durationSec: 60, targetWattsLow: 0, targetWattsHigh: 0, cadence: null },
      { kind: "cooldown", durationSec: 300, targetWattsLow: 120, targetWattsHigh: 160, cadence: null },
    ],
  };

  it("pushes a workout with the Training API body shape, then schedules it", async () => {
    const svc = makeService();
    await putTokens(svc.env, "garmin", "user_1", {
      accessToken: "g-at", refreshToken: "g-rt", expiresAt: Date.now() + 3_600_000, athleteId: "g1", athleteName: null,
    });
    const { seen } = mockFetch({
      "POST https://apis.garmin.com/workoutportal/workout/v2": jsonReply({ workoutId: 777 }),
      "POST https://apis.garmin.com/training-api/schedule/": jsonReply({ scheduleId: 1 }),
    });
    const res = await svc.call("POST", "/api/providers/garmin/workouts", { token: svc.token(), body: { workouts: [workout] } });
    expect(res.json).toEqual({ results: [{ id: "w-1", externalId: "777", status: "sent", message: null }] });
    const body = JSON.parse(seen[0].body);
    expect(body).toEqual(garminWorkoutBody(workout as never));
    expect(body.sport).toBe("CYCLING");
    expect(body.segments[0].steps[1]).toMatchObject({
      stepOrder: 2,
      intensity: "INTERVAL",
      durationType: "TIME",
      durationValue: 720,
      targetType: "POWER",
      targetValueLow: 246,
      targetValueHigh: 258,
      secondaryTargetType: "CADENCE",
    });
    expect(body.segments[0].steps.map((s: { intensity: string }) => s.intensity)).toEqual(["WARMUP", "INTERVAL", "REST", "COOLDOWN"]);
    expect(seen[0].headers.get("authorization")).toBe("Bearer g-at");
    expect(JSON.parse(seen[1].body)).toEqual({ workoutId: 777, date: "2026-12-28" });
  });

  it("reports Strava workouts as unsupported and validates the body", async () => {
    const svc = makeService();
    const res = await svc.call("POST", "/api/providers/strava/workouts", { token: svc.token(), body: { workouts: [workout] } });
    expect(res.json.results[0]).toMatchObject({ id: "w-1", externalId: null, status: "unsupported" });
    const bad = await svc.call("POST", "/api/providers/garmin/workouts", { token: svc.token(), body: { workouts: [{ id: "x" }] } });
    expect(bad.status).toBe(400);
  });

  it("stores pushed activity details and drops deregistered users", async () => {
    const svc = makeService();
    const db = rawDb(svc.env.DB);
    db.prepare("INSERT INTO users VALUES ('user_1', 1)").run();
    db.prepare("INSERT INTO provider_links VALUES ('garmin','g1','user_1',1)").run();
    await svc.call("POST", "/api/webhooks/garmin", {
      body: {
        activityDetails: [
          {
            userId: "g1",
            summaryId: "555-detail",
            activityId: 555,
            summary: { activityName: "Morning ride", activityType: "ROAD_BIKING", startTimeInSeconds: 1766390400, durationInSeconds: 3, distanceInMeters: 30 },
            samples: [
              { startTimeInSeconds: 1766390400, powerInWatts: 200, heartRate: 120, totalDistanceInMeters: 0, elevationInMeters: 4 },
              { startTimeInSeconds: 1766390401, powerInWatts: 220, heartRate: 121, totalDistanceInMeters: 10, elevationInMeters: 4.5 },
              { startTimeInSeconds: 1766390402, powerInWatts: 240, heartRate: 122, totalDistanceInMeters: 20, elevationInMeters: 5 },
            ],
            laps: [{ startTimeInSeconds: 1766390400 }],
          },
        ],
      },
    });
    await svc.settle();
    const a = JSON.parse((db.prepare("SELECT payload FROM provider_activities").get() as { payload: string }).payload);
    expect(a).toMatchObject({ id: "garmin-555", sport: "ride", avgPower: 220, durationSec: 3, startDate: "2025-12-22T08:00:00.000Z" });
    expect(a.streams).toMatchObject({ time: [0, 1, 2], power: [200, 220, 240], heartRate: [120, 121, 122], cadence: null,
      distance: [0, 10, 20], altitude: [4, 4.5, 5] });
    expect(a.laps).toEqual([{ startSec: 0, durationSec: 3, avgPower: 220, avgHeartRate: 121 }]);

    await svc.call("POST", "/api/webhooks/garmin", { body: { deregistrations: [{ userId: "g1" }] } });
    await svc.settle();
    expect(db.prepare("SELECT COUNT(*) AS n FROM provider_links").get()).toEqual({ n: 0 });
  });
});
