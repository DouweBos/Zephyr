// The server's verdict on an uploaded ride (engine/src/ride, spec/engine/progression.md "Judged rides"): compliance,
// the session's load, the route and its segment efforts come from the streams and the plan, never from the device.
import { describe, expect, it } from "vitest";
import {
  type Activity,
  complianceScore,
  computeProgression,
  heightAt,
  judgeRide,
  judgeRoute,
  type JudgedRoute,
  normalizedPower,
  officialEventResult,
  type PlannedSession,
  powerTSS,
  routeHeights,
  stepsFor,
  type TrainingPlan,
  type World,
  type WorkoutCompliance,
  xpAwards,
  xpBonus,
} from "../src/index";
import { ctxAt } from "./support/rules";

const ctx = ctxAt("2026-01-10T00:00:00Z");
const FTP = 250;
const START = "2026-01-09T17:00:00Z";
const noPlan = { weeks: [] } as unknown as TrainingPlan;

/** A 6 km loop: flat, a 1 km climb at 6%, a descent and flat again, with the climb and a sprint as segments. */
const hills: JudgedRoute = {
  id: "test-hills",
  name: "Test Hills",
  style: "hills",
  gainM: 60,
  profile: [],
  lengthM: 6000,
  isClassicClimb: false,
  isLoop: true,
  grades: Array.from({ length: 60 }, (_, k) => (k >= 10 && k < 20 ? 0.06 : k >= 20 && k < 30 ? -0.06 : 0)),
  segments: [
    { id: "hills-climb", name: "Hills Climb", kind: "climb", startM: 1000, endM: 2000 },
    { id: "hills-sprint", name: "Hills Sprint", kind: "sprint", startM: 4000, endM: 4300 },
  ],
};
/** Another 6 km loop, its climb longer and gentler. */
const other: JudgedRoute = {
  ...hills, id: "other", name: "Other", segments: [],
  grades: Array.from({ length: 60 }, (_, k) => (k >= 10 && k < 30 ? 0.03 : k >= 30 && k < 50 ? -0.03 : 0)),
};
const world: World = { routes: [hills, other], climbs: [{ segmentID: "hills-climb", name: "Hills Climb" }], segmentIDs: ["hills-climb", "hills-sprint"] };

/** `seconds` of riding at `speed` m/s on `route` from `startM`, with the route's heights as the ride engine records them. */
function streams(seconds: number, power: (t: number) => number, route = hills, startM = 0, speed = 10) {
  const time = Array.from({ length: seconds }, (_, t) => t);
  const distance = time.map((t) => t * speed);
  const profile = routeHeights(route);
  return {
    time,
    power: time.map(power),
    distance,
    altitude: distance.map((d) => Math.round((40 + heightAt(profile, route.lengthM, true, startM + d)) * 5) / 5),
  };
}

function session(templateID: string, plannedTSS: number): PlannedSession {
  return {
    id: "s1",
    date: "2026-01-08T23:00:00Z",
    kind: { ride: { templateID, variant: "indoor" } },
    plannedTSS,
    durationMinutes: 60,
    status: "completed",
    isKey: true,
    activityID: "z1",
  };
}

const template = ctx.lib.template("vo2-5x4")!;
const steps = stepsFor(template, "indoor");
const workoutSec = steps.reduce((a, s) => a + s.durationSec, 0);
/** The watts the workout asks for (times `share`) from `offset` seconds in, `free` outside it. */
function workoutPower(offset: number, share = 1, free = 150) {
  const targets = steps.flatMap((s) => new Array<number>(s.durationSec).fill(((s.powerLow + s.powerHigh) / 2) * FTP * share));
  return (t: number) => (t >= offset && t - offset < targets.length ? targets[t - offset]! : free);
}

function upload(extra: Partial<Activity>): Activity {
  return {
    id: "z1",
    source: "zephyr",
    name: "VO2",
    sport: "virtualRide",
    startDate: START,
    durationSec: extra.streams?.time.length ?? 0,
    laps: [],
    plannedSessionID: "s1",
    workoutID: "vo2-5x4",
    ...extra,
  };
}

const forged: WorkoutCompliance = {
  intervals: [{ index: 1, seconds: 240, averageWatts: 300, targetWatts: 300, allOut: false }],
  timeInZone: {},
};

describe("judged compliance and session load", () => {
  it("scores the workout from the lap it started on and loads only its part of the ride", () => {
    const ride = 600 + workoutSec + 900;
    const s = streams(ride, workoutPower(600));
    const a = upload({ streams: s, laps: [{ startSec: 0, durationSec: 600 }, { startSec: 600, durationSec: ride - 600 }] });
    const judged = judgeRide(ctx, a, { session: session("vo2-5x4", 80), ftp: FTP, world });
    const c = judged.compliance as WorkoutCompliance;
    expect(c.intervals.length).toBe(5);
    expect(complianceScore(c)).toBeGreaterThan(0.99);
    const window = s.power.slice(600, 600 + workoutSec);
    expect(judged.sessionTSS).toBeCloseTo(powerTSS(window.length, normalizedPower(window)!, FTP), 6);
  });

  it("finds the lap a workout started on when the ride ended before the workout did", () => {
    const ride = 60 + Math.floor(workoutSec / 2);
    const s = streams(ride, workoutPower(60));
    const a = upload({ streams: s, laps: [{ startSec: 0, durationSec: 60 }, { startSec: 60, durationSec: ride - 60 }] });
    const judged = judgeRide(ctx, a, { session: session("vo2-5x4", 80), ftp: FTP, world });
    const c = judged.compliance as WorkoutCompliance;
    expect(Object.values(c.timeInZone).reduce((x, y) => x + y, 0)).toBe(ride - 60);
    expect(judged.sessionTSS).toBeCloseTo(c.actualTSS!, 9);
  });

  it("ignores a forged compliance and session load: the power says the intervals were missed", () => {
    const a = upload({ streams: streams(workoutSec, workoutPower(0, 0.6)), compliance: forged, sessionTSS: 80 });
    const planned = session("vo2-5x4", 80);
    const judged = judgeRide(ctx, a, { session: planned, ftp: FTP, world });
    expect(complianceScore(judged.compliance as WorkoutCompliance)!).toBeLessThan(0.7);
    // The workout was the whole ride, so the ride's own TSS stands for the session.
    expect(judged.sessionTSS).toBeUndefined();
    expect(xpBonus({ ...judged, tss: 80 }, planned)).toBe("none");
    expect(xpBonus({ ...a, tss: 80 }, planned)).toBe("nailed");
  });

  it("judges nothing of a free ride: no workout, no compliance or session load, whatever the device sent", () => {
    const a = upload({ streams: streams(1800, () => 200), workoutID: undefined, compliance: forged, sessionTSS: 999 });
    const judged = judgeRide(ctx, a, { session: session("vo2-5x4", 80), ftp: FTP, world });
    expect(judged.compliance).toBeUndefined();
    expect(judged.sessionTSS).toBeUndefined();
  });
});

describe("judged route and segments", () => {
  it("keeps the route when the heights follow it, and times its segments from the ride's distance", () => {
    const a = upload({ streams: streams(700, () => 200), routeID: "test-hills", distanceM: 7000,
      segmentEfforts: [{ segmentID: "hills-climb", seconds: 10, startSec: 100 }] });
    const judged = judgeRide(ctx, a, { ftp: FTP, world });
    expect(judged.routeID).toBe("test-hills");
    expect(judged.routeStartM).toBe(0);
    const efforts = judged.segmentEfforts as { segmentID: string; seconds: number; startSec: number; avgPower: number; splits: number[] }[];
    expect(efforts.map((e) => [e.segmentID, e.startSec, e.seconds])).toEqual([["hills-climb", 100, 100], ["hills-sprint", 400, 30]]);
    expect(efforts[0]!.avgPower).toBe(200);
    expect(efforts[0]!.splits).toEqual(Array.from({ length: 11 }, (_, k) => k * 10));
    // The trace the ghost replays: the time at each hundredth of the way.
    expect((efforts[0] as unknown as { trace: number[] }).trace).toEqual(Array.from({ length: 101 }, (_, k) => k));
  });

  it("counts each lap's pass, and not a segment begun before the ride started", () => {
    const a = upload({ streams: streams(1300, () => 200, hills, 1500), routeID: "test-hills", routeStartM: 1500 });
    const judged = judgeRide(ctx, a, { ftp: FTP, world });
    expect(judged.routeStartM).toBe(1500);
    const efforts = judged.segmentEfforts as { segmentID: string; startSec: number }[];
    expect(efforts.map((e) => [e.segmentID, e.startSec])).toEqual([["hills-sprint", 250], ["hills-climb", 550], ["hills-sprint", 850], ["hills-climb", 1150]]);
  });

  it("finds the real start when the claimed one doesn't fit, and drops a route the ride never rode", () => {
    const fromKm2 = upload({ streams: streams(3000, () => 200, hills, 2000), routeID: "test-hills" });
    expect(judgeRide(ctx, fromKm2, { ftp: FTP, world }).routeStartM).toBe(2000);
    const lie = upload({ streams: streams(3000, () => 200), routeID: "other", segmentEfforts: [{ segmentID: "hills-climb" }] });
    const judged = judgeRide(ctx, lie, { ftp: FTP, world });
    expect(judged.routeID).toBeUndefined();
    expect(judged.segmentEfforts).toBeUndefined();
    expect(judgeRoute(world, "test-hills", 0, { time: [0, 1] })).toBeUndefined();
  });

  it("awards a route's badge on the server's lap, not the device's distance", () => {
    const short = judgeRide(ctx, upload({ streams: streams(300, () => 200), routeID: "test-hills", distanceM: 6000 }), { ftp: FTP, world });
    const full = judgeRide(ctx, { ...upload({ streams: streams(601, () => 200), routeID: "test-hills" }), id: "z2" }, { ftp: FTP, world });
    expect(short.distanceM).toBe(2990);
    const badge = computeProgression(ctx, [short, full], noPlan, ctx.now, world).routeBadges.find((b) => b.id === "test-hills")!;
    expect(badge.completions).toEqual([START]);
  });
});

describe("event results", () => {
  const result = { eventID: "e", kind: "race", name: "Harbour Crit City", place: 1, fieldSize: 30 };

  it("keeps the device's result as provisional, earning no event XP or race badge", () => {
    const judged = judgeRide(ctx, upload({ streams: streams(1800, () => 200), workoutID: undefined, eventResult: result }), { ftp: FTP, world });
    expect(judged.eventResult?.provisional).toBe(true);
    expect(officialEventResult(judged)).toBeUndefined();
    expect(xpAwards(ctx, [judged], () => undefined)[0]!.eventXP).toBe(0);
    const p = computeProgression(ctx, [judged], noPlan, ctx.now, world);
    expect(p.achievements.find((a) => a.id === "race-win")!.earned).toEqual([]);
  });

  it("keeps a result the server stored over whatever the device sends again", () => {
    const stored = { ...upload({ streams: streams(60, () => 200) }), eventResult: { ...result, place: 7 } };
    const judged = judgeRide(ctx, upload({ streams: streams(60, () => 200), eventResult: result }), { ftp: FTP, world, stored });
    expect(officialEventResult(judged)?.place).toBe(7);
  });
});
