import { describe, expect, it } from "vitest";
import { RiderLock } from "../src/riderLock";
import { rawDb } from "./d1";
import { makeService } from "./helpers";

const op = (opId: string, baseRevision = 0) => ({ opId, baseRevision, op: { kind: "skip", sessionId: "s1" } });

describe("rider lock", () => {
  it("runs writes one after the other, even when one fails", async () => {
    const lock = new RiderLock({} as DurableObjectState, makeService().env);
    const order: string[] = [];
    const slow = lock.run(async () => {
      order.push("a start");
      await new Promise((r) => setTimeout(r, 20));
      order.push("a end");
      throw new Error("refused");
    });
    const fast = lock.run(async () => {
      order.push("b");
      return 2;
    });
    await expect(slow).rejects.toThrow("refused");
    expect(await fast).toBe(2);
    expect(order).toEqual(["a start", "a end", "b"]);
  });

  it("keeps one lock per rider", async () => {
    const svc = makeService();
    await svc.call("POST", "/api/plan/ops", { token: svc.token("a"), body: op("1") });
    await svc.call("POST", "/api/plan/ops", { token: svc.token("b"), body: op("2") });
    await svc.call("POST", "/api/plan/ops", { token: svc.token("a"), body: op("3") });
    const locks = (svc.env.RIDER_LOCK as unknown as { instances: Map<string, unknown> }).instances;
    expect([...locks.keys()].sort()).toEqual(["a", "b"]);
  });

  it("answers a retried op as it did the first time", async () => {
    const svc = makeService();
    const token = svc.token("rider");
    await svc.call("GET", "/api/me", { token });
    const stored = { applied: false, reason: "Today's session is already done." };
    rawDb(svc.env.DB).prepare("INSERT INTO plan_ops VALUES ('rider', 'op-1', ?, 1)").run(JSON.stringify(stored));
    const res = await svc.call("POST", "/api/plan/ops", { token, body: op("op-1") });
    expect(res.status).toBe(200);
    expect(res.json).toEqual(stored);
  });

  it("refuses an op from a revision the backend never made, and 501s new ops until the engine is ported", async () => {
    const svc = makeService();
    const token = svc.token();
    expect((await svc.call("POST", "/api/plan/ops", { token, body: op("x", 5) })).status).toBe(400);
    expect((await svc.call("POST", "/api/plan/ops", { token, body: op("y") })).status).toBe(501);
    expect((await svc.call("POST", "/api/plan/ops", { token, body: { opId: "z", baseRevision: 0, op: { kind: "teleport" } } })).status).toBe(400);
  });
});
