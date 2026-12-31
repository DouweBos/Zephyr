// The community challenges: seeded from the clock, the same for everyone, with a golden ZephyrKit's offline port
// replays (WorldChallengesTests.swift). `WRITE_CHALLENGES_GOLDEN=1` rewrites it when the rules change.
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import {
  type Activity,
  aeolia,
  CHALLENGE_ROSTER,
  challengeDaysLeft,
  challengeProgress,
  challengesAt,
  PEOPLE,
  WEEKLY_CLIMBS,
  WEEKLY_ROUTES,
} from "../src/index";

const FILE = fileURLToPath(new URL("./golden/world/challenges.json", import.meta.url));
/** A Monday morning in June, a Sunday night, the year's end (31 December 2026, 13:00) and New Year's Day 2027. */
const MOMENTS = [1781510400, 1782086399, 1798722000, 1798761600];

const ride = (start: string, extra: Partial<Activity>): Activity =>
  ({ id: start, source: "zephyr", name: "Ride", sport: "virtualRide", startDate: start, durationSec: 3600, laps: [], ...extra }) as Activity;

describe("community challenges", () => {
  it("are the frozen golden, so ZephyrKit's offline challenges are the same", () => {
    const now = MOMENTS.map((at) => ({ at, challenges: challengesAt(at) }));
    if (process.env.WRITE_CHALLENGES_GOLDEN || !existsSync(FILE)) writeFileSync(FILE, `${JSON.stringify(now, null, 1)}\n`);
    expect(now).toEqual(JSON.parse(readFileSync(FILE, "utf8")));
  });

  it("name routes and climbs as the world does", () => {
    for (const [id, name] of WEEKLY_ROUTES) expect(aeolia.routes.find((r) => r.id === id)?.name).toBe(name);
    for (const [segment, , routeID] of WEEKLY_CLIMBS) {
      expect(aeolia.routes.find((r) => r.id === routeID)?.segments.some((s) => s.id === segment)).toBe(true);
    }
  });

  it("run Monday to Monday in UTC, a distance, a route and a climb, the year's end replacing the week's distance", () => {
    const june = challengesAt(MOMENTS[0]!);
    expect(june.map((c) => c.kind)).toEqual(["distance", "route", "climb"]);
    expect(june.every((c) => c.starts === "2026-06-15T00:00:00Z" && c.ends === "2026-06-22T00:00:00Z")).toBe(true);
    const yearEnd = challengesAt(MOMENTS[2]!)[0]!;
    expect(yearEnd).toMatchObject({ id: "year-end-2026", target: 500, starts: "2026-12-24T00:00:00Z", ends: "2027-01-01T00:00:00Z" });
    expect(challengeDaysLeft(yearEnd, MOMENTS[2]!)).toBe(1);
    expect(challengesAt(MOMENTS[3]!)[0]!.id).toMatch(/^distance-w/);
  });

  it("gather riders as the week goes on, never more than the roster", () => {
    expect(CHALLENGE_ROSTER).toBe(PEOPLE);
    const monday = challengesAt(MOMENTS[0]!), sunday = challengesAt(MOMENTS[1]!);
    for (let k = 0; k < 3; k++) {
      expect(sunday[k]!.participants).toBeGreaterThan(monday[k]!.participants);
      expect(sunday[k]!.participants).toBeLessThan(PEOPLE);
    }
  });

  it("count the rider's rides in the window, and award completion to a rider who joined", () => {
    const [distance, route, climb] = challengesAt(MOMENTS[0]!);
    const lap = aeolia.routes.find((r) => r.id === route!.routeID)!.lengthM;
    const rides = [
      ride("2026-06-14T10:00:00Z", { distanceM: 90_000 }),
      ride("2026-06-15T10:00:00Z", { distanceM: 60_000, routeID: route!.routeID, segmentEfforts: [{ segmentID: climb!.segmentID, seconds: 412.4 }] }),
      ride("2026-06-17T10:00:00Z", { distanceM: Math.max(lap, 60_000), routeID: route!.routeID, segmentEfforts: [{ segmentID: climb!.segmentID, seconds: 398.6 }] }),
      ride("2026-06-18T10:00:00Z", { distanceM: 400_000, sport: "other" }),
    ];
    const km = challengeProgress(distance!, rides, true);
    expect(km.value).toBe(Math.round((60 + Math.max(lap, 60_000) / 1000) * 10) / 10);
    expect(km.completedAt).toBe(km.value >= distance!.target ? "2026-06-17T10:00:00Z" : undefined);
    expect(challengeProgress(route!, rides, true, lap)).toMatchObject({ value: lap <= 60_000 ? 2 : 1 });
    expect(challengeProgress(climb!, rides, true)).toEqual({ value: 2, completedAt: "2026-06-15T10:00:00Z", bestSeconds: 399 });
    expect(challengeProgress(climb!, rides, false).completedAt).toBeUndefined();
  });
});
