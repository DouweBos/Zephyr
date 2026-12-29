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
});
