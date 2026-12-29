import { describe, expect, it } from "vitest";
import { LIMITS } from "../src/ratelimit";
import { makeService } from "./helpers";

describe("rate limiting", () => {
  it("429s authorize after the per-user limit", async () => {
    const svc = makeService();
    const token = svc.token();
    for (let i = 0; i < LIMITS.authorize.max; i += 1) {
      expect((await svc.call("POST", "/api/providers/strava/authorize", { token })).status).toBe(200);
    }
    const res = await svc.call("POST", "/api/providers/strava/authorize", { token });
    expect(res.status).toBe(429);
    expect(res.json).toEqual({ error: "rate_limited" });
    // Other users are unaffected.
    expect((await svc.call("POST", "/api/providers/strava/authorize", { token: svc.token("user_2") })).status).toBe(200);
  });

  it("limits public routes per IP with expiring KV counters", async () => {
    const svc = makeService();
    for (let i = 0; i < LIMITS.publicPerIp.max; i += 1) await svc.call("GET", "/api/config", { ip: "198.51.100.1" });
    expect((await svc.call("GET", "/api/config", { ip: "198.51.100.1" })).status).toBe(429);
    expect((await svc.call("GET", "/api/config", { ip: "198.51.100.2" })).status).toBe(200);
    const bucket = [...svc.kv.data.entries()].find(([k]) => k.startsWith("rl:public:198.51.100.1:"))!;
    expect(bucket[1].ttl).toBeGreaterThanOrEqual(60);
  });
});
