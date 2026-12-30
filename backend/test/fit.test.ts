import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { MAX_FIT_BYTES } from "../src/fit";
import { makeService, type Service } from "./helpers";

describe("FIT storage", () => {
  it("puts and gets bytes under the user's key", async () => {
    const svc = makeService();
    const token = svc.token("user_1");
    const bytes = new Uint8Array([14, 16, 1, 2, 3, 4]);
    const put = await svc.call("PUT", "/api/fit/act-1", { token, raw: bytes });
    expect(put.status).toBe(200);
    expect(put.json).toEqual({ key: "users/user_1/fit/act-1.fit", uploads: {}, fit: "unreadable" });
    const get = await svc.call("GET", "/api/fit/act-1", { token });
    expect(get.status).toBe(200);
    expect(get.headers.get("content-type")).toBe("application/vnd.ant.fit");
    expect([...get.bytes]).toEqual([...bytes]);
    expect((await svc.call("GET", "/api/fit/act-1", { token: svc.token("someone_else") })).status).toBe(404);
  });

  it("404s a missing file and 413s an oversized one", async () => {
    const svc = makeService();
    const token = svc.token();
    expect((await svc.call("GET", "/api/fit/missing", { token })).json).toEqual({ error: "not_found" });
    const big = new Uint8Array(MAX_FIT_BYTES + 1);
    const res = await svc.call("PUT", "/api/fit/big", { token, raw: big });
    expect(res.status).toBe(413);
    expect(res.json).toEqual({ error: "too_large" });
  });

  it("rejects path-like ids", async () => {
    const svc = makeService();
    expect((await svc.call("PUT", "/api/fit/..%2Fx", { token: svc.token(), raw: new Uint8Array([1]) })).status).toBe(400);
  });
});

/** A ride the app recorded and the FIT it wrote, from ZephyrKit's goldens (Golden/FITActivityGoldenTests.swift). */
const golden = JSON.parse(readFileSync(resolve(import.meta.dirname, "../../engine/test/golden/fit/activities.json"), "utf8"));
const recordedCase = golden.cases.find((c: { name: string }) => c.name === "full ride with laps");
const recorded = recordedCase.input.activity;
const fitBytes = new Uint8Array(Buffer.from(recordedCase.input.base64, "base64"));
const workoutFIT = new Uint8Array(readFileSync(resolve(import.meta.dirname, "../../Packages/ZephyrKit/Tests/Fixtures/WorkoutImport/intervals.fit")));
const ID = "zephyr-fit-1";

/** The record as a device might send it: its figures and streams wrong on purpose, so the FIT's numbers show. */
function deviceRecord() {
  const n = recorded.streams.time.length;
  return {
    ...recorded,
    id: ID,
    plannedSessionID: "session-x",
    normalizedPower: 999,
    avgPower: 999,
    tss: 999,
    avgHeartRate: 1,
    kilojoules: 1,
    laps: [],
    streams: { time: recorded.streams.time, power: Array.from({ length: n }, () => 100) },
  };
}

async function onboarded(svc: Service) {
  const token = svc.token();
  await svc.call("POST", "/api/onboarding", {
    token,
    body: { profile: { name: "Sam", focus: "allRound", weeklyHours: 8, ftpOverride: 250 }, timeZone: "Europe/Amsterdam" },
  });
  return token;
}

function expectFITNumbers(activity: Record<string, any>) {
  expect(activity.id).toBe(ID);
  expect(activity.name).toBe("Golden ride");
  expect(activity.plannedSessionID).toBe("session-x");
  expect(activity.streams.power).toEqual(recorded.streams.power);
  expect(activity.streams.heartRate).toEqual(recorded.streams.heartRate);
  expect(activity.normalizedPower).toBeCloseTo(recorded.normalizedPower, 9);
  expect(activity.avgPower).toBeCloseTo(recorded.avgPower, 9);
  expect(activity.tss).toBeCloseTo(recorded.tss, 9);
  expect(activity.avgHeartRate).toBeCloseTo(recorded.avgHeartRate, 9);
  expect(activity.kilojoules).toBeCloseTo(recorded.kilojoules, 9);
  expect(activity.laps.map((l: { startSec: number }) => l.startSec)).toEqual([0, 120, 300]);
}

describe("FIT decoding", () => {
  beforeEach(() => {
    vi.useFakeTimers({ toFake: ["Date"] });
    vi.setSystemTime(new Date("2027-01-02T07:30:00Z"));
  });
  afterEach(() => vi.useRealTimers());

  it("recomputes a recorded ride's numbers from its FIT and replans, the device's figures discarded", async () => {
    const svc = makeService();
    const token = await onboarded(svc);
    const put = await svc.call("PUT", `/api/activities/${ID}`, { token, body: { activity: deviceRecord() } });
    expect(put.json.activity.normalizedPower).toBe(100);
    const res = await svc.call("PUT", `/api/fit/${ID}`, { token, raw: fitBytes });
    expect(res.status).toBe(200);
    expect(res.json.fit).toBe("scored");
    expect(res.json.key).toBe(`users/user_1/fit/${ID}.fit`);
    expect(res.json.plan.revision).toBeGreaterThanOrEqual(1);
    expectFITNumbers(res.json.activity);
    expectFITNumbers((await svc.call("GET", `/api/activities/${ID}`, { token })).json);
    expect((await svc.call("GET", "/api/activities", { token })).json.activities).toHaveLength(1);
  });

  it("reads a FIT that came before its record when the record arrives", async () => {
    const svc = makeService();
    const token = await onboarded(svc);
    const early = await svc.call("PUT", `/api/fit/${ID}`, { token, raw: fitBytes });
    expect(early.json.fit).toBe("waiting");
    expect(early.json.activity).toBeUndefined();
    expect((await svc.call("GET", "/api/activities", { token })).json.activities).toHaveLength(0);
    const put = await svc.call("PUT", `/api/activities/${ID}`, { token, body: { activity: deviceRecord() } });
    expect(put.status).toBe(200);
    expectFITNumbers(put.json.activity);
  });

  it("keeps a file it can't read, answers so, and scores the record from its own streams", async () => {
    const svc = makeService();
    const token = await onboarded(svc);
    const garbage = new Uint8Array(Array.from({ length: 300 }, (_, i) => (i * 37) % 256));
    expect((await svc.call("PUT", `/api/fit/${ID}`, { token, raw: garbage })).json.fit).toBe("unreadable");
    const put = await svc.call("PUT", `/api/activities/${ID}`, { token, body: { activity: deviceRecord() } });
    expect(put.json.activity.normalizedPower).toBe(100);
    expect((await svc.call("PUT", `/api/fit/${ID}`, { token, raw: workoutFIT })).json.fit).toBe("noRide");
    expect([...(await svc.call("GET", `/api/fit/${ID}`, { token })).bytes]).toEqual([...workoutFIT]);
    expect((await svc.call("GET", `/api/activities/${ID}`, { token })).json.normalizedPower).toBe(100);
  });
});
