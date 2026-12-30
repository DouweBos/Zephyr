// Rider profile, training summary and chart series rules (spec/engine/rider-profile.md, training-summary.md), ported
// from RiderProfileTests.swift, DashboardTests.swift, HeartRateZonesTests.swift and ActivitySeriesTests.swift. The
// limiter's nudges (eachLimiterTrainsItsFocus, trainMyLimiterEndsWithItsBlockAndSaysSo) belong to the planner's port.
import { describe, expect, it } from "vitest";
import {
  type Activity,
  addSeconds,
  assessRiderProfile,
  assessRiderProfileFromBests,
  dimensionScore,
  type DimensionBests,
  fitnessSeries,
  fitnessTrend,
  type Instant,
  planStreak,
  powerRecords,
  profileScore,
  type RiderProfile,
  SERIES_KINDS,
  SERIES_MAX_POINTS,
  seriesKinds,
  seriesPoints,
  seriesSummary,
  type Sex,
  summaryTotals,
  sustainedRiderType,
  timeInHeartRateZones,
  timeInZones,
  TWENTY_MINUTE_FACTOR,
  type WorkoutStep,
} from "../src/index";
import { ctxAt, epoch, ride } from "./support/rules";

const now = epoch(1_767_000_000);
const lastWeek = addSeconds(now, -7 * 86_400);

function profile(
  sprint: number,
  minute: number,
  five: number,
  twenty: number,
  o: { kg?: number; ftp?: number; date?: Instant; sex?: Sex; handSetFTP?: { watts: number; date: Instant } } = {},
): RiderProfile {
  const date = o.date ?? lastWeek;
  const bests: DimensionBests = {
    neuromuscular: { watts: sprint, date },
    anaerobic: { watts: minute, date },
    map: { watts: five, date },
    ftp: { watts: twenty, date },
  };
  return assessRiderProfileFromBests(bests, o.kg ?? 70, o.ftp, now, o.sex, o.handSetFTP);
}

describe("rider profile", () => {
  it("eachTypeFromItsCurve", () => {
    const sprinter = profile(1_550, 620, 330, 290);
    expect(sprinter.type).toBe("sprinter");
    expect(sprinter.strengths[0]).toBe("neuromuscular");
    expect(sprinter.limiter).not.toBe("neuromuscular");
    const puncheur = profile(1_100, 680, 400, 300);
    expect(puncheur.type).toBe("puncheur");
    expect(puncheur.strengths[0]).toBe("anaerobic");
    const climber = profile(900, 500, 330, 295, { kg: 58 });
    expect(climber.type).toBe("climber");
    expect(climber.limiter).toBe("neuromuscular");
    const timeTrialist = profile(1_100, 600, 410, 378, { kg: 82 });
    expect(timeTrialist.type).toBe("timeTrialist");
    expect(timeTrialist.strengths).toContain("ftp");
    const allrounder = profile(18.2 * 70, 8.8 * 70, 5.2 * 70, (4.4 / 0.93) * 70);
    expect(allrounder.type).toBe("allrounder");
    expect(allrounder.strengths).toEqual([]);
    expect(allrounder.confidence).toBe(2);
  });

  it("scoresPlaceWattsPerKgOnCogganTable", () => {
    const untrained = profile(11.26 * 70, 6.1 * 70, 2.74 * 70, (2.22 / 0.93) * 70);
    expect(untrained.scores.every((s) => dimensionScore(s) === 0)).toBe(true);
    const champion = profile(25.18 * 70, 11.5 * 70, 7.6 * 70, (6.6 / 0.93) * 70);
    expect(champion.scores.every((s) => dimensionScore(s) === 100)).toBe(true);
    const beyond = profile(30 * 70, 6 * 70, 2 * 70, 2 * 70);
    expect(dimensionScore(profileScore(beyond, "neuromuscular")!)).toBe(100);
    expect(dimensionScore(profileScore(beyond, "map")!)).toBe(0);
  });

  it("womenReadAgainstTheWomensTable", () => {
    const untrained = profile(9.29 * 60, 5.03 * 60, 2.26 * 60, (1.83 / 0.93) * 60, { kg: 60, sex: "female" });
    expect(untrained.sex).toBe("female");
    expect(untrained.scores.every((s) => dimensionScore(s) === 0)).toBe(true);
    const champion = profile(19.42 * 60, 9.29 * 60, 6.74 * 60, (5.69 / 0.93) * 60, { kg: 60, sex: "female" });
    expect(champion.scores.every((s) => dimensionScore(s) === 100)).toBe(true);
    const sameWatts = profile(800, 400, 250, 220, { kg: 60 });
    const asWoman = profile(800, 400, 250, 220, { kg: 60, sex: "female" });
    expect(sameWatts.sex).toBe("male");
    asWoman.scores.forEach((s, i) => expect(s.rawScore).toBeGreaterThan(sameWatts.scores[i]!.rawScore + 10));
  });

  it("sustainedPowerPerKgAgainstPerKgToTheZeroPointThreeTwoDecidesClimberOrTimeTrialist", () => {
    expect(sustainedRiderType(300, 72, "male")).toBe("climber");
    expect(sustainedRiderType(300, 74, "male")).toBe("timeTrialist");
    expect(sustainedRiderType(230, 59, "female")).toBe("climber");
    expect(sustainedRiderType(230, 62, "female")).toBe("timeTrialist");
    const at = (kg: number, sex?: Sex) => profile(13.4 * kg, 7.3 * kg, 5.0 * kg, 4.6 * kg, { kg, sex }).type;
    expect(at(66)).toBe("climber");
    expect(at(66, "female")).toBe("timeTrialist");
  });

  it("aHandSetFTPIsTheThresholdOnlyWhenNewerThanTheTwentyMinuteBest", () => {
    const newer = profile(1_200, 600, 350, 300, { handSetFTP: { watts: 310, date: addSeconds(now, -86_400) } });
    expect(profileScore(newer, "ftp")?.watts).toBe(310);
    expect(profileScore(newer, "ftp")?.isHandSet).toBe(true);
    expect(profileScore(newer, "map")?.ratioToFTP).toBe(350 / 310);
    const older = profile(1_200, 600, 350, 300, { handSetFTP: { watts: 310, date: addSeconds(now, -30 * 86_400) } });
    expect(profileScore(older, "ftp")?.watts).toBe(300 * TWENTY_MINUTE_FACTOR);
    expect(profileScore(older, "ftp")?.isHandSet).toBe(false);
    const noBest = assessRiderProfileFromBests({ neuromuscular: { watts: 1_200, date: lastWeek } }, 70, 310, now, undefined, {
      watts: 310,
      date: addSeconds(now, -60 * 86_400),
    });
    expect(profileScore(noBest, "ftp")?.isHandSet).toBe(true);
    expect(noBest.missing).not.toContain("ftp");
    const easyTwenty = profile(1_200, 600, 350, 220, { ftp: 300, handSetFTP: { watts: 300, date: addSeconds(now, -86_400) } });
    expect(easyTwenty.missing).not.toContain("ftp");
  });

  it("aHeavySprinterIsASprinterThoughHisWattsPerKgAreMidTable", () => {
    const heavy = profile(1_600, 750, 360, 320, { kg: 95 });
    expect(heavy.type).toBe("sprinter");
    const sprint = profileScore(heavy, "neuromuscular")!;
    expect(dimensionScore(sprint)).toBeLessThan(50);
    expect(sprint.ratioToFTP).toBeGreaterThan(5);
  });

  it("theSameShapeIsAClimberWhenLightAndATimeTrialistWhenHeavy", () => {
    const at = (kg: number) => profile(13.4 * kg, 7.3 * kg, 5.0 * kg, 4.6 * kg, { kg }).type;
    expect(at(60)).toBe("climber");
    expect(at(82)).toBe("timeTrialist");
  });

  it("notEnoughDataSaysWhichEffortsWouldCompleteIt", () => {
    const noSprint = assessRiderProfileFromBests(
      { anaerobic: { watts: 600, date: lastWeek }, map: { watts: 350, date: lastWeek }, ftp: { watts: 300, date: lastWeek } },
      70,
      undefined,
      now,
    );
    expect(noSprint.missing).toEqual(["neuromuscular"]);
    expect(noSprint.type).toBeUndefined();
    expect(noSprint.limiter).toBeUndefined();
    expect(profile(560, 600, 350, 300).missing).toEqual(["neuromuscular"]);
    expect(profile(1_200, 600, 350, 220, { ftp: 280 }).missing).toContain("ftp");
  });

  it("onlyTheLast90DaysCount", () => {
    const at = (daysAgo: number, meanMax: Record<string, number>) => ride(`r${daysAgo}`, addSeconds(now, -daysAgo * 86_400), { meanMax });
    const old = at(120, { "5": 1_500, "60": 700, "300": 380, "1200": 330 });
    const recent = at(10, { "60": 600, "300": 350, "1200": 300 });
    const result = assessRiderProfile([old, recent], 70, undefined, now);
    expect(result.missing).toEqual(["neuromuscular"]);
    expect(profileScore(result, "ftp")?.watts).toBe(300 * TWENTY_MINUTE_FACTOR);
  });

  it("oldBestsAndCloseCallsLowerTheConfidence", () => {
    const fresh = profile(1_550, 620, 330, 290);
    const stale = profile(1_550, 620, 330, 290, { date: addSeconds(now, -60 * 86_400) });
    expect(fresh.type).toBe("sprinter");
    expect(fresh.confidence).toBe(2);
    expect(stale.type).toBe("sprinter");
    expect(stale.confidence).toBe(1);
    const close = profile(1_500, 700, 330, 290);
    expect(close.type).toBe("sprinter");
    expect(close.confidence).toBe(0);
  });
});

describe("training summary", () => {
  const start = epoch(1_767_000_000);
  const series = (daily: number[]) => {
    const activities = daily.flatMap((tss, day) => (tss > 0 ? [ride(`d${day}`, addSeconds(start, day * 86_400 + 3600), { tss })] : []));
    return fitnessSeries(ctxAt(), activities, start, addSeconds(start, (daily.length - 1) * 86_400), { initialFitness: 50, initialFatigue: 50 });
  };

  it("trendFollowsFitness", () => {
    expect(fitnessTrend(series(Array(40).fill(80)))!.direction).toBe("improving");
    expect(fitnessTrend(series(Array(40).fill(10)))!.direction).toBe("dropping");
    expect(fitnessTrend(series(Array(40).fill(50)))!.direction).toBe("holding");
  });

  it("totalsAndTimeInZones", () => {
    const streamed = ride("s", start, {
      durationSec: 120,
      distanceM: 1000,
      streams: { time: Array.from({ length: 120 }, (_, i) => i), power: [...Array(60).fill(150), ...Array(60).fill(300)] },
    });
    const steady: Activity = { ...ride("n", addSeconds(start, 86_400), { normalizedPower: 180, tss: 50 }), source: "strava" };
    const totals = summaryTotals([streamed, steady], start, addSeconds(start, 7 * 86_400));
    expect(totals).toEqual({ activities: 2, seconds: 3720, distanceM: 1000, elevationM: 0, tss: 50 });
    const zones = timeInZones([streamed, steady], 250);
    expect(zones["2"]).toBe(3660);
    expect(zones["5"]).toBe(60);
  });

  it("recordsBeatEarlierRidesOnly", () => {
    const old = ride("o", start, { meanMax: { "60": 400, "300": 300 } });
    const fresh = ride("n", addSeconds(start, 40 * 86_400), { meanMax: { "60": 420, "300": 290, "1200": 260 } });
    const records = powerRecords([old, fresh], addSeconds(start, 30 * 86_400));
    expect(records.map((r) => r.seconds)).toEqual([60]);
    expect(records[0]?.previous).toBe(400);
  });

  it("streakCountsWeeksOnPlan", () => {
    const w = (pairs: number[][]) => pairs.map(([planned, done]) => ({ planned: planned!, done: done! }));
    expect(planStreak(w([[400, 100], [400, 380], [400, 300], [420, 400]]))).toBe(3);
    expect(planStreak(w([[400, 380], [400, 100]]))).toBe(0);
  });

  it("heartRateTimeInZonesIsSummedAndRidesWithoutPowerCountByHeartRateAlone", () => {
    const at = epoch(1_780_000_000);
    const both = ride("b", at, {
      durationSec: 120,
      streams: {
        time: Array.from({ length: 120 }, (_, i) => i),
        power: Array(120).fill(150),
        heartRate: [...Array(60).fill(140), ...Array(60).fill(175)],
      },
    });
    const heartOnly: Activity = { ...ride("h", at, { avgHeartRate: 155 }), source: "strava" };
    const planned: WorkoutStep[] = [
      { kind: "steady", durationSec: 3600, powerLow: 1.0, powerHigh: 1.0, allOut: false, freeRide: false, maxSustainable: false, cues: [] },
    ];
    expect(timeInZones([both, heartOnly], 250, (a) => (a.id === "h" ? planned : undefined))).toEqual({ "2": 120 });
    expect(timeInHeartRateZones([both, heartOnly], 170)).toEqual({ "2": 60, "5": 60, "3": 3600 });
    const bare: Activity = { ...ride("x", at), source: "strava" };
    expect(timeInZones([bare], 250, () => planned)).toEqual({ "4": 3600 });
    expect(timeInHeartRateZones([bare], 170)).toEqual({});
  });
});

describe("activity series", () => {
  const streamsOf = (seconds: number, gps = false) => {
    const time = Array.from({ length: seconds }, (_, i) => i);
    return {
      time,
      power: time.map((t) => 200 + (t % 10)),
      heartRate: time.map(() => 140),
      cadence: time.map((t) => (t % 60 < 10 ? 0 : 90)),
      latlng: gps ? time.map((t) => [52.0 + t * 0.0001, 5.0]) : undefined,
      distance: gps ? undefined : time.map((t) => t * 10),
      altitude: time.map((t) => t / 100),
    };
  };

  it("everyStreamBecomesABoundedChartLine", () => {
    const streams = streamsOf(7200);
    expect(seriesKinds(streams)).toEqual(SERIES_KINDS);
    for (const kind of SERIES_KINDS) {
      const points = seriesPoints(kind, streams);
      expect(points.length).toBeGreaterThan(0);
      expect(points.length).toBeLessThanOrEqual(SERIES_MAX_POINTS);
    }
    expect(Math.abs((seriesPoints("speed", streams).at(-1)?.value ?? 0) - 36)).toBeLessThan(0.01);
    expect(seriesSummary("cadence", streams)?.average).toBe(90);
  });

  it("speedComesFromTheGPSTrackWithoutADistanceStream", () => {
    const speed = seriesPoints("speed", streamsOf(600, true)).at(-1)!.value;
    expect(Math.abs(speed - 40.03)).toBeLessThan(0.2);
    expect(seriesKinds(undefined)).toEqual([]);
  });
});
