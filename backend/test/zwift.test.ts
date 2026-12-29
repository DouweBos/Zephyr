import { createHmac } from "node:crypto";
import { describe, expect, it } from "vitest";
import { toZwo } from "../src/providers/zwift";
import { rawDb } from "./d1";
import { makeService } from "./helpers";

const workout = {
  id: "w-2",
  date: "2026-12-29",
  name: "VO2 5x4 <hard> & fun",
  description: "Five by four",
  ftp: 300,
  steps: [
    { kind: "warmup" as const, durationSec: 600, targetWattsLow: 150, targetWattsHigh: 225, cadence: null },
    { kind: "active" as const, durationSec: 240, targetWattsLow: 345, targetWattsHigh: 355, cadence: 100 },
    { kind: "recovery" as const, durationSec: 240, targetWattsLow: 150, targetWattsHigh: 150, cadence: null },
    { kind: "cooldown" as const, durationSec: 300, targetWattsLow: 120, targetWattsHigh: 180, cadence: null },
  ],
};

describe("Zwift ZWO", () => {
  it("encodes absolute watts as fractions of ftp with an ftpOverride", () => {
    const zwo = toZwo(workout);
    expect(zwo).toContain("<author>Zephyr</author>");
    expect(zwo).toContain("<name>VO2 5x4 &lt;hard&gt; &amp; fun</name>");
    expect(zwo).toContain("<sportType>bike</sportType>");
    expect(zwo).toContain("<ftpOverride>300</ftpOverride>");
    expect(zwo).toContain('<Warmup Duration="600" PowerLow="0.500" PowerHigh="0.750"/>');
    expect(zwo).toContain('<SteadyState Duration="240" Power="1.167" Cadence="100"/>');
    expect(zwo).toContain('<SteadyState Duration="240" Power="0.500"/>');
    expect(zwo).toContain('<Cooldown Duration="300" PowerLow="0.600" PowerHigh="0.400"/>');
    // Round-trip: fraction × ftpOverride gives back the planned watts.
    expect(Math.round(1.167 * 300)).toBe(350);
  });

  it("rides all-out efforts free", () => {
    const allOut = { kind: "active" as const, durationSec: 1200, targetWattsLow: 0, targetWattsHigh: 0, cadence: null };
    expect(toZwo({ ...workout, steps: [allOut] })).toContain('<FreeRide Duration="1200"/>');
  });
});

describe("Zwift webhook", () => {
  const body = JSON.stringify({
    activity: {
      id_str: "abc123",
      profileId: 99,
      name: "Zwift - Tempus Fugit",
      sport: "CYCLING",
      startDate: "2026-12-23T18:00:00.000Z",
      endDate: "2026-12-23T19:00:00.000Z",
      movingTimeInMs: 3_590_000,
      distanceInMeters: 40000,
      avgWatts: 250,
      avgHeartRate: 150,
    },
  });
  const sign = (secret: string) => createHmac("sha256", secret).update(body).digest("hex");

  it("rejects a missing or wrong signature", async () => {
    const svc = makeService();
    expect((await svc.call("POST", "/api/webhooks/zwift", { raw: body })).status).toBe(401);
    const bad = await svc.call("POST", "/api/webhooks/zwift", { raw: body, headers: { "x-zwift-signature": sign("wrong") } });
    expect(bad.status).toBe(401);
  });

  it("stores a signed activity for the linked user", async () => {
    const svc = makeService();
    const db = rawDb(svc.env.DB);
    db.prepare("INSERT INTO users VALUES ('user_1', 1)").run();
    db.prepare("INSERT INTO provider_links VALUES ('zwift','99','user_1',1)").run();
    const res = await svc.call("POST", "/api/webhooks/zwift", { raw: body, headers: { "x-zwift-signature": sign("zwift-hook") } });
    expect(res.status).toBe(200);
    expect(res.json).toEqual({ ok: true, stored: 1 });
    const a = JSON.parse((db.prepare("SELECT payload FROM provider_activities").get() as { payload: string }).payload);
    expect(a).toMatchObject({ id: "zwift-abc123", source: "zwift", sport: "virtualRide", durationSec: 3600, movingSec: 3590, avgPower: 250, kilojoules: 900 });
  });
});
