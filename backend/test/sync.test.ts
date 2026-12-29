import { describe, expect, it } from "vitest";
import { CURSOR_OVERLAP_MS } from "../src/sync";
import { rawDb } from "./d1";
import { makeService } from "./helpers";

const rec = (over: Record<string, unknown>) => ({ kind: "plan", id: "p1", updatedAt: 1000, deleted: false, payload: { v: 1 }, ...over });

describe("sync", () => {
  it("last write wins on updatedAt; older writes are ignored", async () => {
    const svc = makeService();
    const token = svc.token();
    let res = await svc.call("PUT", "/api/sync", { token, body: { records: [rec({ updatedAt: 2000, payload: { v: 2 } })] } });
    expect(res.status).toBe(200);
    expect(res.json.accepted).toBe(1);
    expect(typeof res.json.now).toBe("number");

    res = await svc.call("PUT", "/api/sync", { token, body: { records: [rec({ updatedAt: 1500, payload: { v: 1 } })] } });
    expect(res.status).toBe(200);
    expect(res.json.accepted).toBe(0);

    res = await svc.call("PUT", "/api/sync", { token, body: { records: [rec({ updatedAt: 3000, payload: { v: 3 } })] } });
    expect(res.json.accepted).toBe(1);

    const pull = await svc.call("GET", "/api/sync?since=0", { token });
    expect(pull.json.records).toEqual([{ kind: "plan", id: "p1", updatedAt: 3000, deleted: false, payload: { v: 3 } }]);
  });

  it("stores every kind, extracts indexed columns, and keeps users apart", async () => {
    const svc = makeService();
    const token = svc.token("a");
    await svc.call("PUT", "/api/sync", {
      token,
      body: {
        records: [
          rec({ kind: "settings", id: "anything", payload: { focus: "climbing" } }),
          rec({ kind: "workout", id: "w1", payload: { startDate: "2026-12-20T08:00:00Z", source: "zephyr" } }),
          rec({ kind: "strength", id: "s1", payload: { performedAt: "2026-12-21T18:00:00Z" } }),
          rec({ kind: "customWorkout", id: "custom-1", payload: { name: "Over-unders", notation: "wu10@45-70 3x(8@95, 4@55)" } }),
        ],
      },
    });
    const db = rawDb(svc.env.DB);
    expect(db.prepare("SELECT started_at, source FROM completed_workouts").get()).toEqual({
      started_at: "2026-12-20T08:00:00Z",
      source: "zephyr",
    });
    expect(db.prepare("SELECT performed_at FROM strength_logs").get()).toEqual({ performed_at: "2026-12-21T18:00:00Z" });
    const pull = await svc.call("GET", "/api/sync?since=0", { token });
    expect(pull.json.records.map((r: { kind: string; id: string }) => `${r.kind}:${r.id}`).sort()).toEqual([
      "customWorkout:custom-1",
      "settings:settings",
      "strength:s1",
      "workout:w1",
    ]);
    const other = await svc.call("GET", "/api/sync?since=0", { token: svc.token("b") });
    expect(other.json.records).toEqual([]);
  });

  it("filters on server receive time, not the client's updatedAt", async () => {
    const svc = makeService();
    const token = svc.token();
    // Client clock far in the past: the record must still show up for a pull after the push.
    await svc.call("PUT", "/api/sync", { token, body: { records: [rec({ updatedAt: 5 })] } });
    const db = rawDb(svc.env.DB);
    const serverAt = (db.prepare("SELECT server_updated_at AS t FROM plans").get() as { t: number }).t;
    let pull = await svc.call("GET", `/api/sync?since=${serverAt - 1}`, { token });
    expect(pull.json.records).toHaveLength(1);
    expect(pull.json.records[0].updatedAt).toBe(5);
    pull = await svc.call("GET", `/api/sync?since=${serverAt}`, { token });
    expect(pull.json.records).toHaveLength(0);
    expect(pull.json.now).toBeLessThanOrEqual(Date.now() - CURSOR_OVERLAP_MS + 1);
  });

  it("tombstones return payload null", async () => {
    const svc = makeService();
    const token = svc.token();
    await svc.call("PUT", "/api/sync", { token, body: { records: [rec({ updatedAt: 1 })] } });
    await svc.call("PUT", "/api/sync", { token, body: { records: [rec({ updatedAt: 2, deleted: true, payload: { v: 9 } })] } });
    const pull = await svc.call("GET", "/api/sync?since=0", { token });
    expect(pull.json.records).toEqual([{ kind: "plan", id: "p1", updatedAt: 2, deleted: true, payload: null }]);
  });

  it("rejects bad records and more than 500", async () => {
    const svc = makeService();
    const token = svc.token();
    expect((await svc.call("PUT", "/api/sync", { token, body: { records: [rec({ kind: "nope" })] } })).status).toBe(400);
    expect((await svc.call("PUT", "/api/sync", { token, body: { records: [rec({ updatedAt: "x" })] } })).status).toBe(400);
    expect((await svc.call("PUT", "/api/sync", { token, body: {} })).json).toEqual({ error: "bad_request" });
    const many = Array.from({ length: 501 }, (_, i) => rec({ id: `p${i}` }));
    expect((await svc.call("PUT", "/api/sync", { token, body: { records: many } })).status).toBe(413);
    const ok = Array.from({ length: 500 }, (_, i) => rec({ id: `p${i}` }));
    expect((await svc.call("PUT", "/api/sync", { token, body: { records: ok } })).json.accepted).toBe(500);
    expect((await svc.call("GET", "/api/sync?since=abc", { token })).status).toBe(400);
  });
});
