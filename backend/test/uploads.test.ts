import { afterEach, describe, expect, it, vi } from "vitest";
import { putTokens } from "../src/providers/tokens";
import { jsonReply, mockFetch } from "./fetch";
import { makeService, type Service } from "./helpers";

afterEach(() => vi.unstubAllGlobals());

const ICU = "https://intervals.icu/api/v1/athlete/0/activities";
const STRAVA = "https://www.strava.com/api/v3/uploads";
const fit = new Uint8Array([14, 16, 1, 2, 3, 4]);

async function connect(svc: Service, provider: "strava" | "intervals", user = "user_1") {
  await putTokens(svc.env, provider, user, {
    accessToken: `${provider}-at`, refreshToken: "rt", expiresAt: Date.UTC(9999, 0, 1), athleteId: "a1", athleteName: "Sam Rider",
  });
}

describe("ride uploads to Strava", () => {
  it("uploads a finished ride's FIT to a connected Strava as a fit file with Zephyr's external id", async () => {
    const svc = makeService();
    await connect(svc, "strava");
    const { seen } = mockFetch({ [`POST ${STRAVA}`]: jsonReply({ id_str: "9001", status: "Your activity is still being processed." }, 201) });
    const put = await svc.call("PUT", "/api/fit/zephyr-ride-1", { token: svc.token(), raw: fit });
    expect(put.status).toBe(200);
    expect(put.json.uploads).toEqual({ strava: "sent" });
    expect(seen[0].headers.get("authorization")).toBe("Bearer strava-at");
    expect(seen[0].body).toContain('name="data_type"');
    expect(seen[0].body).toContain("fit");
    expect(seen[0].body).toContain("zephyr-zephyr-ride-1");
    expect(seen[0].body).toContain('filename="zephyr-ride-1.fit"');
  });

  it("names the upload with the title the rider saved the ride under", async () => {
    const svc = makeService();
    await connect(svc, "strava");
    const token = svc.token();
    const activity = { id: "zephyr-ride-1", source: "zephyr", name: "Polder Loop on Aeolia", sport: "virtualRide", startDate: "2026-12-30T09:00:00Z", durationSec: 3600, laps: [], visibility: "private" };
    mockFetch({});
    expect((await svc.call("PUT", "/api/activities/zephyr-ride-1", { token, body: { activity } })).status).toBe(200);
    const { seen } = mockFetch({ [`POST ${STRAVA}`]: jsonReply({ id_str: "9001" }, 201) });
    await svc.call("PUT", "/api/fit/zephyr-ride-1", { token, raw: fit });
    expect(seen[0].body).toContain('name="name"');
    expect(seen[0].body).toContain("Polder Loop on Aeolia");
    const stored = await svc.call("GET", "/api/activities/zephyr-ride-1", { token });
    expect(stored.json.activity?.visibility ?? stored.json.visibility).toBe("private");
  });

  it("passes over a token without write access for good, and retries an outage", async () => {
    const svc = makeService();
    await connect(svc, "strava");
    mockFetch({ [`POST ${STRAVA}`]: jsonReply({ message: "Authorization Error" }, 401) });
    expect((await svc.call("PUT", "/api/fit/zephyr-ride-1", { token: svc.token(), raw: fit })).json.uploads).toEqual({ strava: "rejected" });
    mockFetch({ [`POST ${STRAVA}`]: jsonReply({ message: "busy" }, 503) });
    expect((await svc.call("PUT", "/api/fit/zephyr-ride-2", { token: svc.token(), raw: fit })).status).toBe(502);
  });

  it("never sends a ride twice to a provider that took it when another one failed", async () => {
    const svc = makeService();
    await connect(svc, "strava");
    await connect(svc, "intervals");
    const first = mockFetch({ [`POST ${STRAVA}`]: jsonReply({ id_str: "1" }, 201), [`POST ${ICU}`]: jsonReply({ error: "busy" }, 429) });
    expect((await svc.call("PUT", "/api/fit/zephyr-ride-1", { token: svc.token(), raw: fit })).status).toBe(502);
    expect(first.seen.map((r) => new URL(r.url).host)).toEqual(["www.strava.com", "intervals.icu"]);
    const retry = mockFetch({ [`POST ${STRAVA}`]: jsonReply({ id_str: "2" }, 201), [`POST ${ICU}`]: jsonReply({ id: "i1" }, 201) });
    const put = await svc.call("PUT", "/api/fit/zephyr-ride-1", { token: svc.token(), raw: fit });
    expect(put.json.uploads).toEqual({ strava: "sent", intervals: "sent" });
    expect(retry.seen.map((r) => new URL(r.url).host)).toEqual(["intervals.icu"]);
  });
});

describe("backfilling rides on connecting", () => {
  async function storeRide(svc: Service, id: string, startedAt: string) {
    const token = svc.token();
    const activity = { id, source: "zephyr", name: "Ride", sport: "virtualRide", startDate: startedAt.replace(/\.\d+Z$/, "Z"), durationSec: 3600, laps: [] };
    expect((await svc.call("PUT", `/api/activities/${id}`, { token, body: { activity } })).status).toBe(200);
    mockFetch({});
    await svc.call("PUT", `/api/fit/${id}`, { token, raw: fit });
  }

  it("uploads the last 90 days of stored rides to intervals.icu, skipping older ones and ones it already has", async () => {
    const svc = makeService();
    const day = (back: number) => new Date(Date.now() - back * 86_400_000).toISOString();
    await storeRide(svc, "recent", day(3));
    await storeRide(svc, "month", day(40));
    await storeRide(svc, "old", day(120));
    await connect(svc, "intervals");
    const { seen } = mockFetch({ [`POST ${ICU}`]: jsonReply({ id: "i1" }, 201) });
    const res = await svc.call("POST", "/api/providers/intervals/backfill", { token: svc.token(), body: { days: 90 } });
    expect(res.status).toBe(200);
    expect(res.json).toEqual({ rides: 2, sent: 2, already: 0, rejected: 0, failed: 0 });
    expect(seen.map((r) => new URL(r.url).searchParams.get("external_id")).sort()).toEqual(["zephyr:month", "zephyr:recent"]);
    const again = await svc.call("POST", "/api/providers/intervals/backfill", { token: svc.token(), body: { days: 90 } });
    expect(again.json).toMatchObject({ sent: 0, already: 2 });
  });

  it("refuses more than 90 days, a provider without uploads, and a rider who isn't connected", async () => {
    const svc = makeService();
    const token = svc.token();
    await connect(svc, "intervals");
    expect((await svc.call("POST", "/api/providers/intervals/backfill", { token, body: { days: 365 } })).status).toBe(400);
    expect((await svc.call("POST", "/api/providers/garmin/backfill", { token, body: { days: 90 } })).status).toBe(404);
    expect((await svc.call("POST", "/api/providers/strava/backfill", { token, body: { days: 90 } })).status).toBe(404);
  });
});
