import { afterEach, describe, expect, it, vi } from "vitest";
import { duration, mapIntervalsActivity, workoutText } from "../src/providers/intervals";
import { getTokens, putTokens } from "../src/providers/tokens";
import { jsonReply, mockFetch } from "./fetch";
import { makeService, type Service } from "./helpers";

afterEach(() => vi.unstubAllGlobals());

const ATHLETE = "https://intervals.icu/api/v1/athlete/0";

const workout = (id: string, date: string) => ({
  id,
  date,
  name: "Sweet spot 3x12",
  description: "Three by twelve at 90%",
  ftp: 280,
  steps: [
    { kind: "warmup", durationSec: 600, targetWattsLow: 140, targetWattsHigh: 196, cadence: null },
    { kind: "active", durationSec: 720, targetWattsLow: 246, targetWattsHigh: 258, cadence: 90 },
    { kind: "recovery", durationSec: 90, targetWattsLow: 140, targetWattsHigh: 140, cadence: null },
    { kind: "rest", durationSec: 60, targetWattsLow: 0, targetWattsHigh: 0, cadence: null },
    { kind: "cooldown", durationSec: 300, targetWattsLow: 120, targetWattsHigh: 160, cadence: null },
  ],
});

async function connect(svc: Service, user = "user_1") {
  await putTokens(svc.env, "intervals", user, {
    accessToken: "icu-at", refreshToken: null, expiresAt: Date.UTC(9999, 0, 1), athleteId: "i123", athleteName: "Sam Rider",
  });
}

describe("intervals.icu OAuth", () => {
  it("asks for activity and calendar write with PKCE, and stores the never-expiring token with the athlete", async () => {
    const svc = makeService();
    const auth = await svc.call("POST", "/api/providers/intervals/authorize", { token: svc.token() });
    const url = new URL(auth.json.url);
    expect(url.origin + url.pathname).toBe("https://intervals.icu/oauth/authorize");
    expect(url.searchParams.get("scope")).toBe("ACTIVITY:WRITE,CALENDAR:WRITE");
    expect(url.searchParams.get("client_id")).toBe("icu-id");
    expect(url.searchParams.get("code_challenge_method")).toBe("S256");
    const state = url.searchParams.get("state")!;

    const { seen } = mockFetch({
      "POST https://intervals.icu/api/oauth/token": jsonReply({
        token_type: "Bearer", access_token: "icu-at", scope: "ACTIVITY:WRITE,CALENDAR:WRITE", athlete: { id: "i123", name: "Sam Rider" },
      }),
    });
    const cb = await svc.call("GET", `/api/oauth/intervals/callback?code=abc&state=${state}`);
    expect(cb.headers.get("location")).toBe("zephyr://connections/intervals?status=connected");
    const form = new URLSearchParams(seen[0].body);
    expect(form.get("client_secret")).toBe("icu-secret");
    expect(form.get("code_verifier")).toBeTruthy();
    expect(svc.kv.data.get("tokens:intervals:user_1")!.value).not.toContain("icu-at");
    expect(await getTokens(svc.env, "intervals", "user_1")).toMatchObject({ accessToken: "icu-at", refreshToken: null, athleteId: "i123", athleteName: "Sam Rider" });

    const list = await svc.call("GET", "/api/providers", { token: svc.token() });
    expect(list.json.find((p: { id: string }) => p.id === "intervals")).toMatchObject({ connected: true, athleteName: "Sam Rider" });
  });

  it("revokes the app on disconnect", async () => {
    const svc = makeService();
    await connect(svc);
    const { seen } = mockFetch({ "DELETE https://intervals.icu/api/v1/disconnect-app": jsonReply({}) });
    expect((await svc.call("DELETE", "/api/providers/intervals", { token: svc.token() })).status).toBe(200);
    expect(seen[0].headers.get("authorization")).toBe("Bearer icu-at");
    expect(await getTokens(svc.env, "intervals", "user_1")).toBeNull();
  });
});

describe("intervals.icu workout text", () => {
  it("writes absolute watts in sections, ramps warmups up and cooldowns down, and leaves open steps free", () => {
    expect(workoutText(workout("w", "2026-12-30") as never)).toBe(
      ["Warmup", "- 10m ramp 140-196w", "", "Main set", "- 12m 252w 90rpm", "- 1m30s 140w", "- Free ride 1m", "", "Cooldown", "- 5m ramp 160-120w"].join("\n"),
    );
    expect(duration(3600)).toBe("1h");
    expect(duration(45)).toBe("45s");
    expect(duration(5430)).toBe("1h30m30s");
  });
});

describe("intervals.icu calendar", () => {
  it("upserts planned workouts by Zephyr's id", async () => {
    const svc = makeService();
    await connect(svc);
    const { seen } = mockFetch({
      [`POST ${ATHLETE}/events/bulk`]: jsonReply([{ id: 901, external_id: "zephyr:w-1" }]),
    });
    const res = await svc.call("POST", "/api/providers/intervals/workouts", { token: svc.token(), body: { workouts: [workout("w-1", "2026-12-30")] } });
    expect(res.json.results).toEqual([{ id: "w-1", externalId: "901", status: "sent", message: null }]);
    const sent = new URL(seen[0].url);
    expect(sent.searchParams.get("upsert")).toBe("true");
    const [event] = JSON.parse(seen[0].body);
    expect(event).toMatchObject({
      category: "WORKOUT", type: "Ride", start_date_local: "2026-12-30T00:00:00", name: "Sweet spot 3x12",
      external_id: "zephyr:w-1", moving_time: 1770,
    });
    expect(event.description).toContain("Three by twelve at 90%\n\nWarmup\n- 10m ramp 140-196w");
  });

  it("syncs a window: upserts what's planned, deletes Zephyr's dropped events and never the rider's own", async () => {
    const svc = makeService();
    await connect(svc);
    const { seen } = mockFetch({
      [`POST ${ATHLETE}/events/bulk`]: jsonReply([{ id: 901, external_id: "zephyr:w-1" }]),
      [`GET ${ATHLETE}/events`]: jsonReply([
        { id: 901, external_id: "zephyr:w-1" },
        { id: 902, external_id: "zephyr:w-dropped" },
        { id: 903, external_id: null, name: "Club ride" },
        { id: 904, external_id: "trainerroad:x" },
      ]),
      [`PUT ${ATHLETE}/events/bulk-delete`]: jsonReply({ eventsDeleted: 1 }),
    });
    const res = await svc.call("PUT", "/api/providers/intervals/calendar", {
      token: svc.token(), body: { from: "2026-12-29", to: "2027-01-04", workouts: [workout("w-1", "2026-12-30")] },
    });
    expect(res.status).toBe(200);
    expect(res.json).toEqual({ results: [{ id: "w-1", externalId: "901", status: "sent", message: null }], removed: 1 });
    const listed = new URL(seen[1].url);
    expect([listed.searchParams.get("oldest"), listed.searchParams.get("newest"), listed.searchParams.get("category")]).toEqual(["2026-12-29", "2027-01-04", "WORKOUT"]);
    expect(JSON.parse(seen[2].body)).toEqual([{ external_id: "zephyr:w-dropped" }]);
  });

  it("clears Zephyr's events with an empty sync, and rejects bad windows", async () => {
    const svc = makeService();
    await connect(svc);
    const { seen } = mockFetch({
      [`GET ${ATHLETE}/events`]: jsonReply([{ id: 902, external_id: "zephyr:w-1" }]),
      [`PUT ${ATHLETE}/events/bulk-delete`]: jsonReply({ eventsDeleted: 1 }),
    });
    const res = await svc.call("PUT", "/api/providers/intervals/calendar", { token: svc.token(), body: { from: "2026-12-29", to: "2027-01-04", workouts: [] } });
    expect(res.json).toEqual({ results: [], removed: 1 });
    expect(seen.map((s) => s.method)).toEqual(["GET", "PUT"]);
    const tooLong = await svc.call("PUT", "/api/providers/intervals/calendar", { token: svc.token(), body: { from: "2026-01-01", to: "2026-12-31", workouts: [] } });
    expect(tooLong.status).toBe(400);
    const outside = await svc.call("PUT", "/api/providers/intervals/calendar", {
      token: svc.token(), body: { from: "2026-12-29", to: "2027-01-04", workouts: [workout("w-1", "2027-02-01")] },
    });
    expect(outside.status).toBe(400);
    expect((await svc.call("PUT", "/api/providers/strava/calendar", { token: svc.token(), body: { from: "2026-12-29", to: "2027-01-04", workouts: [] } })).status).toBe(404);
  });

  it("404s a calendar sync when not connected", async () => {
    const svc = makeService();
    const res = await svc.call("PUT", "/api/providers/intervals/calendar", { token: svc.token(), body: { from: "2026-12-29", to: "2027-01-04", workouts: [] } });
    expect(res.status).toBe(404);
  });
});

describe("intervals.icu ride uploads", () => {
  const fit = new Uint8Array([14, 16, 1, 2, 3, 4]);

  it("forwards a stored FIT to intervals.icu with Zephyr's external id", async () => {
    const svc = makeService();
    await connect(svc);
    const { seen } = mockFetch({ [`POST ${ATHLETE}/activities`]: jsonReply({ id: "i55", activities: [{ id: "i55" }] }, 201) });
    const put = await svc.call("PUT", "/api/fit/zephyr-ride-1", { token: svc.token(), raw: fit });
    expect(put.status).toBe(200);
    expect(put.json.uploads).toEqual({ intervals: "sent" });
    const url = new URL(seen[0].url);
    expect(url.searchParams.get("external_id")).toBe("zephyr:zephyr-ride-1");
    expect(seen[0].headers.get("authorization")).toBe("Bearer icu-at");
    expect(seen[0].headers.get("content-type")).toContain("multipart/form-data");
    expect(seen[0].body).toContain('name="file"; filename="zephyr-ride-1.fit"');
  });

  it("fails the upload so the app retries when intervals.icu is down, but stores the FIT anyway", async () => {
    const svc = makeService();
    await connect(svc);
    mockFetch({ [`POST ${ATHLETE}/activities`]: jsonReply({ error: "busy" }, 429) });
    const put = await svc.call("PUT", "/api/fit/zephyr-ride-1", { token: svc.token(), raw: fit });
    expect(put.status).toBe(502);
    expect(svc.r2.objects.has("users/user_1/fit/zephyr-ride-1.fit")).toBe(true);
  });

  it("passes over a file intervals.icu refuses for good", async () => {
    const svc = makeService();
    await connect(svc);
    mockFetch({ [`POST ${ATHLETE}/activities`]: jsonReply({ error: "bad file" }, 422) });
    const put = await svc.call("PUT", "/api/fit/zephyr-ride-1", { token: svc.token(), raw: fit });
    expect(put.status).toBe(200);
    expect(put.json.uploads).toEqual({ intervals: "rejected" });
  });

  it("never calls intervals.icu for a rider who isn't connected", async () => {
    const svc = makeService();
    const { fn } = mockFetch({});
    expect((await svc.call("PUT", "/api/fit/zephyr-ride-1", { token: svc.token(), raw: fit })).json.uploads).toEqual({});
    expect(fn).not.toHaveBeenCalled();
  });
});

describe("intervals.icu activities", () => {
  it("maps summaries and skips Strava-sourced rides and Zephyr's own uploads", async () => {
    const svc = makeService();
    await connect(svc);
    const { seen } = mockFetch({
      [`GET ${ATHLETE}/activities`]: jsonReply([
        {
          id: "i77", name: "Wahoo ride", type: "Ride", source: "WAHOO", start_date: "2026-12-27T09:00:00Z", elapsed_time: 5400,
          moving_time: 5200, distance: 52000, total_elevation_gain: 410, icu_average_watts: 201, icu_weighted_avg_watts: 220,
          average_heartrate: 141, max_heartrate: 171, average_cadence: 88, icu_joules: 1_085_400,
        },
        { id: "i78", name: "From Strava", type: "Ride", source: "STRAVA", start_date: "2026-12-26T09:00:00Z" },
        { id: "i79", name: "Zephyr ride", type: "VirtualRide", source: "OAUTH_CLIENT", external_id: "zephyr:z1", start_date: "2026-12-25T09:00:00Z" },
      ]),
    });
    const after = Math.floor(Date.parse("2026-12-20T12:00:00Z") / 1000);
    const res = await svc.call("GET", `/api/providers/intervals/activities?after=${after}`, { token: svc.token() });
    expect(new URL(seen[0].url).searchParams.get("oldest")).toBe("2026-12-20");
    expect(res.json.activities).toHaveLength(1);
    expect(res.json.activities[0]).toMatchObject({
      id: "intervals-i77", source: "intervals", sport: "ride", startDate: "2026-12-27T09:00:00.000Z", durationSec: 5400,
      avgPower: 201, normalizedPower: 220, kilojoules: 1085, streams: null,
    });
  });

  it("maps types to sports", () => {
    const base = { id: 1, start_date: "2026-12-27T09:00:00Z" };
    expect(mapIntervalsActivity({ ...base, type: "VirtualRide" })?.sport).toBe("virtualRide");
    expect(mapIntervalsActivity({ ...base, type: "WeightTraining" })?.sport).toBe("strength");
    expect(mapIntervalsActivity({ ...base, type: "Run" })?.sport).toBe("other");
  });
});
