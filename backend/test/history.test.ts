// The history as the apps feed it now: rides from devices and providers, ratings and deletions, each replanning.
import { generateKeyPairSync } from "node:crypto";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { resetProviderTokenForTests } from "../src/push";
import { jsonReply, mockFetch } from "./fetch";
import { makeService, type Service } from "./helpers";

const NOW = new Date("2027-01-08T07:30:00Z");
const ONBOARDING = { profile: { name: "Sam", focus: "allRound", weeklyHours: 8, ftpOverride: 250 }, timeZone: "Europe/Amsterdam" };
const op = (opId: string, o: Record<string, unknown>, baseRevision = 1) => ({ opId, baseRevision, op: o });

async function onboarded(svc: Service, user = "user_1") {
  const token = svc.token(user);
  const res = await svc.call("POST", "/api/onboarding", { token, body: ONBOARDING });
  return { token, plan: res.json.plan };
}

/** An hour on the trainer yesterday, with power, as a Mac records it; the device's own load figures are wrong on purpose. */
function ride(id: string, start = "2027-01-07T17:00:00Z", source = "zephyr") {
  const power = Array.from({ length: 3600 }, () => 250);
  return {
    id,
    source,
    name: "Polder ring",
    sport: "virtualRide",
    startDate: start,
    durationSec: 3600,
    laps: [],
    tss: 999,
    normalizedPower: 400,
    streams: {
      time: power.map((_, i) => i),
      power,
      heartRate: null,
      cadence: null,
      latlng: power.map((_, i) => [52 + i * 1e-5, 5.123456]),
      distance: power.map((_, i) => i * 9.87),
    },
  };
}

describe("the history", () => {
  beforeEach(() => {
    vi.useFakeTimers({ toFake: ["Date"] });
    vi.setSystemTime(NOW);
    resetProviderTokenForTests();
  });
  afterEach(() => {
    vi.useRealTimers();
    vi.unstubAllGlobals();
  });

  it("scores a device's ride again from its streams, keeps its route only thinned for a map, and replans", async () => {
    const svc = makeService();
    const { token } = await onboarded(svc);
    const res = await svc.call("PUT", "/api/activities/zephyr-1", { token, body: { activity: ride("zephyr-1") } });
    expect(res.status).toBe(200);
    expect(res.json.activity.normalizedPower).toBe(250);
    expect(res.json.activity.tss).toBeCloseTo(100, 0);
    expect(res.json.activity.streams.latlng).toBeUndefined();
    expect(res.json.activity.streams.distance[2]).toBe(20);
    expect(res.json.activity.track.length).toBeLessThanOrEqual(401);
    expect(res.json.activity.track.at(-1)).toEqual([52.03599, 5.12346]);
    expect(res.json.plan.revision).toBeGreaterThanOrEqual(1);
    const list = await svc.call("GET", "/api/activities", { token });
    expect(list.json.activities).toHaveLength(1);
    expect(list.json.activities[0].streams).toBeUndefined();
    expect(list.json.activities[0].track).toBeUndefined();
    expect((await svc.call("GET", "/api/activities/zephyr-1", { token })).json.streams.power).toHaveLength(3600);
    expect((await svc.call("PUT", "/api/activities/other", { token, body: { activity: ride("zephyr-1") } })).status).toBe(400);
  });

  it("keeps one copy of a ride from two services, the one with power", async () => {
    const svc = makeService();
    const { token } = await onboarded(svc);
    const bare = { ...ride("strava-9", "2027-01-07T17:01:00Z", "strava"), streams: undefined, normalizedPower: undefined, tss: undefined };
    await svc.call("PUT", "/api/activities/strava-9", { token, body: { activity: bare } });
    await svc.call("PUT", "/api/activities/zephyr-2", { token, body: { activity: ride("zephyr-2") } });
    const ids = (await svc.call("GET", "/api/activities", { token })).json.activities.map((a: { id: string }) => a.id);
    expect(ids).toEqual(["zephyr-2"]);
  });

  it("takes a rating, and forgets a deleted ride for good", async () => {
    const svc = makeService();
    const { token } = await onboarded(svc);
    await svc.call("PUT", "/api/activities/zephyr-3", { token, body: { activity: ride("zephyr-3") } });
    const rated = await svc.call("PATCH", "/api/activities/zephyr-3", { token, body: { sessionRPE: 7 } });
    expect(rated.json.activity.sessionRPE).toBe(7);
    expect((await svc.call("PATCH", "/api/activities/nope", { token, body: { sessionRPE: 7 } })).status).toBe(404);
    expect((await svc.call("DELETE", "/api/activities/zephyr-3", { token })).status).toBe(200);
    expect((await svc.call("GET", "/api/activities", { token })).json.activities).toEqual([]);
    await svc.call("PUT", "/api/activities/zephyr-3", { token, body: { activity: ride("zephyr-3") } });
    expect((await svc.call("GET", "/api/activities", { token })).json.activities).toEqual([]);
  });

  it("reviews an imported ride against the session it rode: compliance scored from its power and the week's verdict", async () => {
    const svc = makeService();
    const { token } = await onboarded(svc);
    const sat = await svc.call("POST", "/api/plan/ops", { token, body: op("r", { kind: "schedule", workoutId: "vo2-5x4", day: "2027-01-08" }) });
    const sessionId = sat.json.sessionId as string;
    const steps = (await import("@zephyr/engine")).bundledLibrary().template("vo2-5x4")!.steps;
    const power = [...new Array(600).fill(140), ...steps.flatMap((s) => new Array(s.durationSec).fill(((s.powerLow + s.powerHigh) / 2) * 250))];
    const strava = {
      ...ride("strava-5", "2027-01-08T05:00:00Z", "strava"),
      durationSec: power.length,
      plannedSessionID: sessionId,
      streams: { time: power.map((_, i) => i), power },
    };
    const put = await svc.call("PUT", "/api/activities/strava-5", { token, body: { activity: strava } });
    expect(put.json.messages).toBeInstanceOf(Array);
    const detail = (await svc.call("GET", "/api/activities/strava-5", { token })).json;
    expect(detail.review.sessionId).toBe(sessionId);
    expect(["asPlanned", "overdone", "cutShort"]).toContain(detail.review.verdict);
    expect(detail.review.compliance.intervals.length).toBe(5);
    expect(detail.review.compliance.intervals.every((i: { averageWatts: number; targetWatts: number }) => Math.abs(i.averageWatts / i.targetWatts - 1) < 0.1)).toBe(true);
    await svc.call("PUT", "/api/activities/zephyr-6", { token, body: { activity: ride("zephyr-6") } });
    // A Zephyr ride carries the compliance the app saved, so the backend doesn't score it again.
    expect((await svc.call("GET", "/api/activities/zephyr-6", { token })).json.review?.compliance ?? null).toBeNull();
  });

  it("schedules, switches indoors, puts weeks back and changes settings through ops", async () => {
    const svc = makeService();
    const { token, plan } = await onboarded(svc);
    const sat = await svc.call("POST", "/api/plan/ops", { token, body: op("a", { kind: "schedule", workoutId: "ss-2x20", day: "2027-01-09" }) });
    expect(sat.json.applied).toBe(true);
    expect(sat.json.sessionId).toBeTruthy();
    expect(sat.json.workoutId).toBe("ss-2x20");
    const outdoor = sat.json.plan.sessions.find((s: { session: { kind: { ride?: { variant: string } }; status: string }; date: string }) =>
      s.date > "2027-01-08" && s.session.kind.ride?.variant === "outdoor" && s.session.status === "planned");
    if (outdoor) {
      const v = await svc.call("POST", "/api/plan/ops", { token, body: op("b", { kind: "setVariant", sessionId: outdoor.id, variant: "indoor" }, 2) });
      expect(v.json.plan.sessions.find((s: { id: string }) => s.id === outdoor.id).session.kind.ride.variant).toBe("indoor");
    }
    const back = await svc.call("POST", "/api/plan/ops", { token, body: op("c", { kind: "restore", weeks: plan.plan.weeks.slice(0, 1) }) });
    expect(back.json.applied).toBe(true);
    expect(back.json.plan.plan.weeks[0]).toEqual(plan.plan.weeks[0]);
    const settings = await svc.call("POST", "/api/plan/ops", { token, body: op("d", { kind: "settings", fields: { weeklyHours: 4 } }) });
    expect(settings.json.applied).toBe(true);
    expect((await svc.call("GET", "/api/profile", { token })).json.fields.weeklyHours.value).toBe(4);
    const bad = await svc.call("POST", "/api/plan/ops", { token, body: op("e", { kind: "settings", fields: { checkIns: {} } }) });
    expect(bad.status).toBe(400);
    const limiter = await svc.call("POST", "/api/plan/ops", { token, body: op("f", { kind: "limiter", on: true }) });
    expect(limiter.json.applied).toBe(true);
    expect((await svc.call("GET", "/api/profile", { token })).json.fields.trainsLimiter.value).toBe(true);
  });

  it("answers the dashboard's fixed windows beside the range", async () => {
    const svc = makeService();
    const { token } = await onboarded(svc);
    await svc.call("PUT", "/api/activities/zephyr-4", { token, body: { activity: ride("zephyr-4") } });
    const p = (await svc.call("GET", "/api/progress?range=all", { token })).json;
    expect(p.totalsByDays["7"].activities).toBe(1);
    expect(p.powerCurve90["60"]).toBe(250);
    expect(p.weeklyLoad).toHaveLength(12);
    expect(p.ftpHistory.length).toBeGreaterThan(0);
    expect(p.zones28).toBeDefined();
    const today = (await svc.call("GET", "/api/today", { token })).json;
    expect(today.nudgeNotes).toEqual([]);
    expect(today.ongoingBreak).toBeNull();
  });
});

describe("provider rides", () => {
  afterEach(() => vi.unstubAllGlobals());

  it("imports a provider's rides into the history on request", async () => {
    const svc = makeService();
    const { token } = await onboarded(svc);
    const kv = svc.kv as unknown as { data: Map<string, { value: string }> };
    // A connected Strava without the OAuth round trip: tokens and the link as the callback leaves them.
    const { putTokens, saveLink } = await import("../src/providers/tokens");
    await saveLink(svc.env, "strava", "4242", "user_1", Date.now());
    await putTokens(svc.env, "strava", "user_1", { accessToken: "at", refreshToken: "rt", expiresAt: Date.now() + 3_600_000, athleteId: "4242", athleteName: "Sam" });
    expect(kv.data.size).toBeGreaterThan(0);
    mockFetch({
      "GET https://www.strava.com/api/v3/athlete/activities": jsonReply([
        { id: 77, name: "Lunch Ride", type: "Ride", sport_type: "Ride", start_date: new Date(Date.now() - 86_400_000).toISOString(), elapsed_time: 3600, moving_time: 3500, average_watts: 200 },
      ]),
      "GET https://www.strava.com/api/v3/activities/77": jsonReply({ id: 77, name: "Lunch Ride", type: "Ride", sport_type: "Ride", start_date: new Date(Date.now() - 86_400_000).toISOString(), elapsed_time: 3600, moving_time: 3500, average_watts: 200 }),
      "GET https://www.strava.com/api/v3/activities/77/streams": jsonReply({}),
    });
    const res = await svc.call("POST", "/api/providers/strava/import", { token, body: { after: 0 } });
    expect(res.status).toBe(200);
    expect(res.json.added).toBe(1);
    const list = await svc.call("GET", "/api/activities", { token });
    expect(list.json.activities[0]).toMatchObject({ id: "strava-77", source: "strava" });
    expect(list.json.activities[0].startDate).not.toContain(".");
  });

  it("replans from a webhook's ride and tells the rider's phone about the level it earned", async () => {
    const { privateKey } = generateKeyPairSync("ec", { namedCurve: "P-256" });
    const svc = makeService({
      APNS_AUTH_KEY: privateKey.export({ format: "pem", type: "pkcs8" }).toString(),
      APNS_KEY_ID: "KEY123",
      APNS_TEAM_ID: "TEAM456",
    });
    const { token } = await onboarded(svc);
    await svc.call("POST", "/api/push/tokens", { token, body: { token: "b2".repeat(32), kind: "device", environment: "production" } });
    const { putTokens, saveLink } = await import("../src/providers/tokens");
    await saveLink(svc.env, "strava", "4242", "user_1", Date.now());
    await putTokens(svc.env, "strava", "user_1", { accessToken: "at", refreshToken: "rt", expiresAt: Date.now() + 3_600_000, athleteId: "4242", athleteName: "Sam" });
    const start = new Date(Date.now() - 3 * 3_600_000).toISOString();
    const { seen } = mockFetch({
      "GET https://www.strava.com/api/v3/activities/88": jsonReply({ id: 88, name: "Long ride", type: "Ride", sport_type: "Ride", start_date: start, elapsed_time: 7200, moving_time: 7200, average_watts: 190 }),
      "GET https://www.strava.com/api/v3/activities/88/streams": jsonReply({}),
      "POST https://api.push.apple.com/3/device/": () => new Response(null, { status: 200 }),
    });
    await svc.call("POST", "/api/webhooks/strava", { body: { object_type: "activity", object_id: 88, aspect_type: "create", owner_id: 4242 } });
    await svc.settle();
    const list = await svc.call("GET", "/api/activities", { token });
    expect(list.json.activities.map((a: { id: string }) => a.id)).toEqual(["strava-88"]);
    const push = seen.find((s) => s.url.startsWith("https://api.push.apple.com/"));
    expect(push).toBeDefined();
    expect(JSON.parse(push!.body).aps.alert.title).toBe("Level 2");
    // Strava deleting it takes it out of the history too.
    await svc.call("POST", "/api/webhooks/strava", { body: { object_type: "activity", object_id: 88, aspect_type: "delete", owner_id: 4242 } });
    await svc.settle();
    expect((await svc.call("GET", "/api/activities", { token })).json.activities).toEqual([]);
  });
});
