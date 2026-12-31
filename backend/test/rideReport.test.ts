import { describe, expect, it } from "vitest";
import { makeService, type Service } from "./helpers";

const iso = (back: number) => new Date(Date.now() - back * 86_400_000).toISOString().replace(/\.\d+Z$/, "Z");
const ride = (id: string, back: number, extra: Record<string, unknown> = {}) => ({
  id, source: "zephyr", name: "Ride", sport: "virtualRide", startDate: iso(back), durationSec: 3600, laps: [], tss: 60, ...extra,
});

async function onboarded(svc: Service) {
  const token = svc.token();
  const body = { profile: { name: "Sam", focus: "allRound", weeklyHours: 8, ftpOverride: 250, hasSmartTrainer: true }, timeZone: "Europe/Amsterdam" };
  expect((await svc.call("POST", "/api/onboarding", { token, body })).status).toBe(200);
  return token;
}

describe("the ride report", () => {
  it("reports a finished ride against the week, form and bests without saving it", async () => {
    const svc = makeService();
    const token = await onboarded(svc);
    const earlier = ride("zephyr-earlier", 20, { meanMax: { "5": 800, "60": 420 } });
    expect((await svc.call("PUT", `/api/activities/${earlier.id}`, { token, body: { activity: earlier } })).status).toBe(200);
    const now = ride("zephyr-now", 0, { tss: 90, meanMax: { "5": 760, "60": 450, "300": 300 } });
    const res = await svc.call("POST", "/api/ride-report", { token, body: { activity: now } });
    expect(res.status).toBe(200);
    expect(res.json.week.plannedTSS).toBeGreaterThan(0);
    expect(res.json.week.rideTSS).toBe(90);
    expect(res.json.week.doneTSS).toBeGreaterThanOrEqual(90);
    expect(res.json.form.after.fatigue).toBeGreaterThan(res.json.form.before.fatigue);
    expect(res.json.bests).toEqual({
      windowDays: 90,
      durations: [{ seconds: 5, ride: 760, best: 800 }, { seconds: 60, ride: 450, best: 420 }, { seconds: 300, ride: 300 }, { seconds: 1200 }],
    });
    const list = await svc.call("GET", "/api/activities", { token });
    expect(JSON.stringify(list.json)).not.toContain("zephyr-now");
  });

  it("refuses a body that isn't a ride", async () => {
    const svc = makeService();
    const res = await svc.call("POST", "/api/ride-report", { token: svc.token(), body: { activity: { id: "x" } } });
    expect(res.status).toBe(400);
  });
});
