import { ChallengesAnswer } from "@zephyr/api";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeService } from "./helpers";

// The year's end, Thursday 31 December 2026 at 13:00 UTC.
const NOW = new Date("2026-12-31T13:00:00Z");
const ONBOARDING = { profile: { name: "Sam", focus: "allRound", weeklyHours: 8 }, timeZone: "Europe/Amsterdam", trainingArea: { latitude: 52.37, longitude: 4.9 } };

describe("community challenges", () => {
  beforeEach(() => {
    vi.useFakeTimers({ toFake: ["Date"] });
    vi.setSystemTime(NOW);
  });
  afterEach(() => vi.useRealTimers());

  it("are public and the same for everyone: the year's end, a route and a climb", async () => {
    const svc = makeService();
    const res = await svc.call("GET", "/api/world/challenges");
    expect(res.status).toBe(200);
    const answer = ChallengesAnswer.parse(res.json);
    expect(answer.challenges.map((c) => c.kind)).toEqual(["distance", "route", "climb"]);
    expect(answer.challenges[0]).toMatchObject({ id: "year-end-2026", target: 500, ends: "2027-01-01T00:00:00Z" });
    expect(answer.challenges.every((c) => c.participants > 100 && c.rider === undefined)).toBe(true);
    expect((await svc.call("GET", "/api/world/challenges")).json).toEqual(res.json);
  });

  it("count the rider's uploaded rides, add them to the participants on joining and award completion", async () => {
    const svc = makeService();
    const token = svc.token("rider");
    expect((await svc.call("POST", "/api/onboarding", { token, body: ONBOARDING })).status).toBe(200);
    expect((await svc.call("GET", "/api/challenges")).status).toBe(401);
    for (const [id, start, km] of [["a", "2026-12-26T09:00:00Z", 260], ["b", "2026-12-30T09:00:00Z", 250], ["c", "2026-12-20T09:00:00Z", 90]] as const) {
      const activity = { id, source: "zephyr", name: "Ride", sport: "virtualRide", startDate: start, durationSec: 3600, distanceM: km * 1000, laps: [] };
      expect((await svc.call("PUT", `/api/activities/${id}`, { token, body: { activity } })).status).toBe(200);
    }
    const before = ChallengesAnswer.parse((await svc.call("GET", "/api/challenges", { token })).json);
    const yearEnd = before.challenges[0]!;
    expect(yearEnd.rider).toEqual({ value: 510, joined: false });

    const joined = await svc.call("POST", `/api/challenges/${yearEnd.id}/join`, { token });
    expect(joined.status).toBe(200);
    const after = ChallengesAnswer.parse(joined.json).challenges[0]!;
    expect(after.rider).toEqual({ value: 510, joined: true, completedAt: "2026-12-30T09:00:00Z" });
    expect(after.participants).toBe(yearEnd.participants + 1);
    const pub = ChallengesAnswer.parse((await svc.call("GET", "/api/world/challenges")).json);
    expect(pub.challenges[0]!.participants).toBe(after.participants);
    expect((await svc.call("POST", "/api/challenges/distance-w1/join", { token })).status).toBe(404);
  });
});
