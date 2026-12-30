import { describe, expect, it, vi } from "vitest";

// Expanding every workout once per isolate takes a moment on a loaded machine.
vi.setConfig({ testTimeout: 30_000 });
import { makeService } from "./helpers";

describe("catalog", () => {
  it("serves the workouts without an account, cached by content", async () => {
    const svc = makeService();
    const res = await svc.call("GET", "/api/catalog");
    expect(res.status).toBe(200);
    expect(res.json.workouts.length).toBeGreaterThan(250);
    expect(res.json.strengthSessions.length).toBeGreaterThan(0);
    expect(res.json.exercises.length).toBeGreaterThan(0);
    const tag = res.headers.get("etag");
    expect(tag).toMatch(/^"[0-9a-f]{24}"$/);
    const again = await svc.call("GET", "/api/catalog", { headers: { "if-none-match": tag! } });
    expect(again.status).toBe(304);
  });

  it("holds unique ids and the fields the app needs", async () => {
    const { json } = await makeService().call("GET", "/api/catalog");
    const ids = json.workouts.map((w: { id: string }) => w.id);
    expect(new Set(ids).size).toBe(ids.length);
    for (const w of json.workouts) {
      expect(typeof w.name).toBe("string");
      expect(typeof w.notation).toBe("string");
      expect(typeof w.category).toBe("string");
    }
  });

  it("serves every workout expanded, so no client parses notation or scores a workout", async () => {
    const { json } = await makeService().call("GET", "/api/catalog");
    const ss = json.workouts.find((w: { id: string }) => w.id === "ss-3x12");
    expect(ss.indoor.steps.length).toBeGreaterThan(3);
    expect(ss.indoor.durationSec).toBe(ss.indoor.steps.reduce((t: number, s: { durationSec: number }) => t + s.durationSec, 0));
    expect(ss.indoor.tss).toBeGreaterThan(50);
    expect(ss.outdoor.intensityFactor).toBeGreaterThan(0.7);
    expect(ss.indoor.zoneSeconds).toHaveLength(7);
    expect(ss.indoor.efforts.length).toBeGreaterThan(0);
    expect(json.families).toContain(ss.family === ss.id ? ss.id : expect.any(String));
    expect(json.zones).toHaveLength(7);
    // Lengths come expanded too: the plan picks them by id.
    expect(json.workouts.some((w: { id: string }) => /-\d+m$/.test(w.id))).toBe(true);
  });
});
