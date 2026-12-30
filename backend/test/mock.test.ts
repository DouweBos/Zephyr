// The apps' mock backend: the committed bundle is the current backend, and it plans in a bare JavaScript context.
import { readFileSync } from "node:fs";
import { createContext, runInContext } from "node:vm";
import { describe, expect, it } from "vitest";
// @ts-expect-error: a plain .mjs script without types
import { bundle, OUTPUT } from "../mock/build.mjs";

describe("mock backend", () => {
  it("is built from the backend as it stands (npm run build:mock)", async () => {
    expect(readFileSync(OUTPUT, "utf8") === (await bundle())).toBe(true);
  }, 60_000);

  it("seeds a rider and answers Today and plan ops without node or a network", async () => {
    const logs: string[] = [];
    const sandbox = createContext({ zephyrLog: (level: string, text: string) => logs.push(`${level}: ${text}`) });
    runInContext(readFileSync(OUTPUT, "utf8"), sandbox);
    const call = (msg: unknown) =>
      new Promise<any>((resolve) => sandbox.ZephyrMockBackend.call(JSON.stringify(msg), (r: string) => resolve(JSON.parse(r))));
    expect(await call({ op: "start" })).toEqual({ ok: true });
    const { id } = await call({ op: "create" });
    const now = Date.parse("2027-01-08T07:30:00Z");
    const profile = { name: "Sam", focus: "allRound", weeklyHours: 8, hasSmartTrainer: true };
    expect(await call({ op: "seed", id, now, rider: { userId: "sam", profile, onboarded: true, activities: [], timeZone: "Europe/Amsterdam", historyWeeks: 2 } })).toEqual({ ok: true });
    const today = await call({ op: "request", id, request: { method: "GET", path: "/api/today", userId: "sam", now } });
    expect(today.status).toBe(200);
    expect(JSON.parse(today.body).onboarded).toBe(true);
    const plan = JSON.parse((await call({ op: "request", id, request: { method: "GET", path: "/api/plan", userId: "sam", now } })).body);
    const ride = plan.sessions.find((s: { date: string; session: { status: string } }) => s.date > "2027-01-08" && s.session.status === "planned");
    const body = JSON.stringify({ opId: "o1", baseRevision: plan.revision, op: { kind: "skip", sessionId: ride.id } });
    const skipped = JSON.parse((await call({ op: "request", id, request: { method: "POST", path: "/api/plan/ops", userId: "sam", now, body } })).body);
    expect(skipped.applied).toBe(true);
    expect(skipped.plan.revision).toBe(plan.revision + 1);
    expect(logs.filter((l) => l.startsWith("error"))).toEqual([]);
  }, 60_000);

  it("connects providers without their sign-in, and logs what the backend sends them", async () => {
    const sandbox = createContext({ zephyrLog: () => undefined });
    runInContext(readFileSync(OUTPUT, "utf8"), sandbox);
    const call = (msg: unknown) =>
      new Promise<any>((resolve) => sandbox.ZephyrMockBackend.call(JSON.stringify(msg), (r: string) => resolve(JSON.parse(r))));
    await call({ op: "start" });
    const { id } = await call({ op: "create" });
    const now = Date.parse("2027-01-08T07:30:00Z");
    const ride = { id: "strava-1", source: "strava", name: "Lunch Ride", startDate: "2027-01-08T06:00:00Z", durationSec: 3600, tss: 50 };
    const profile = { name: "Sam", focus: "allRound", weeklyHours: 8, hasSmartTrainer: true, ftpOverride: 250 };
    await call({ op: "seed", id, now, rider: { userId: "sam", profile, onboarded: true, activities: [], timeZone: "Europe/Amsterdam", historyWeeks: 1, connections: ["strava"], providerRides: { strava: [ride] } } });
    const request = async (method: string, path: string, body?: unknown) => {
      const res = await call({ op: "request", id, request: { method, path, userId: "sam", now, body: body === undefined ? undefined : JSON.stringify(body) } });
      return { status: res.status, json: JSON.parse(res.body) };
    };
    expect((await request("POST", "/api/providers/garmin/authorize", {})).json).toEqual({ url: "zephyr://connections/garmin?status=connected" });
    const links = (await request("GET", "/api/providers")).json;
    expect(links.filter((l: { connected: boolean }) => l.connected).map((l: { id: string }) => l.id).sort()).toEqual(["garmin", "strava"]);
    expect((await request("POST", "/api/providers/strava/import", { after: 0 })).json.added).toBe(1);
    const sent = (await request("POST", "/api/plan/send", {})).json.deliveries;
    expect(sent.map((d: { provider: string }) => d.provider)).toEqual(["garmin"]);
    const { log } = await call({ op: "providerLog", id });
    expect(log.find((e: { provider: string; kind: string }) => e.provider === "garmin" && e.kind === "workouts").ids.length).toBe(sent[0].sent);
  }, 60_000);
});
