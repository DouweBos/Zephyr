// Training load, fitness, critical power and test results rules (spec/engine/training-load.md, ftp-estimation.md,
// power-zones.md, fitness-tests.md), ported from MetricsTests.swift, FitnessForecastTests.swift, FTPConfidenceTests.swift,
// ThresholdHeartRateTests.swift, DashboardTests.swift and LibraryTests.swift.
import { describe, expect, it } from "vitest";
import {
  type Activity,
  addSeconds,
  confidenceNote,
  curveSince,
  estimateCriticalPower,
  estimateCriticalPowerFrom,
  fatigueTimeConstant,
  fitnessForecast,
  fitnessSeries,
  type FitnessPoint,
  formatTestResult,
  formState,
  isRealFTPChange,
  meanMax,
  normalizedPower,
  plannedLoad,
  POWER_ZONES,
  powerTSS,
  powerZone,
  type PlannedSession,
  scoreActivity,
  testFTP,
  testResults,
  testThresholdHeartRate,
  thresholdHeartRate,
  type TrainingPlan,
  zoneWatts,
} from "../src/index";
import { fixture } from "./support/metrics";
import { cal, ctxAt, epoch, profile, ride, sam } from "./support/rules";

describe("training load", () => {
  it("steadyHourAtFTPIsOneHundredTSS", () => {
    const np = normalizedPower(Array(3600).fill(250))!;
    expect(Math.abs(np - 250)).toBeLessThan(0.01);
    expect(Math.abs(powerTSS(3600, np, 250) - 100)).toBeLessThan(0.01);
  });

  it("variablePowerHasHigherNormalizedThanAverage", () => {
    const power = Array.from({ length: 1800 }, (_, i) => (i % 60 < 30 ? 400 : 100));
    expect(normalizedPower(power)!).toBeGreaterThan(250);
  });

  it("heartRateFallbackWhenNoPower", () => {
    const activity: Activity = { ...ride("a", epoch(1_780_000_000)), source: "strava", avgHeartRate: 150 };
    const { activity: scored, method } = scoreActivity(ctxAt(), activity, 250, sam);
    expect(method).toBe("heartRate");
    expect(scored.tss!).toBeGreaterThan(50);
    expect(scored.tss!).toBeLessThan(100);
  });

  it("fitnessRisesWithLoadAndFormDropsAfterHardDays", () => {
    const ctx = ctxAt();
    const start = cal.startOfDay(epoch(1_750_000_000));
    const activities = Array.from({ length: 14 }, (_, day) => ride(String(day), addSeconds(start, day * 86_400 + 3600), { tss: 100 }));
    const series = fitnessSeries(ctx, activities, start, addSeconds(start, 13 * 86_400));
    expect(series.length).toBe(14);
    expect(series.at(-1)!.fitness).toBeGreaterThan(series[0]!.fitness);
    expect(series.at(-1)!.fatigue).toBeGreaterThan(series.at(-1)!.fitness);
    expect(series.at(-1)!.form).toBeLessThan(0);
    expect(formState(-40)).toBe("overreaching");
  });

  it("fatigueConstantAndThresholdHeartRateAreTheRiders", () => {
    // Periodization.rampPoints belongs to the planner's port.
    const rider = profile({ maxHeartRate: 190 });
    expect(thresholdHeartRate(rider)).toBe(171);
    expect(fatigueTimeConstant(rider)).toBe(7);
    const own = { ...rider, thresholdHeartRateOverride: 165, fatigueDays: 20 };
    expect(thresholdHeartRate(own)).toBe(165);
    expect(fatigueTimeConstant(own)).toBe(12);
  });

  it("theTwentyMinuteTestsLastTwentyMinutesSetThresholdHR", () => {
    const power = [...Array(900).fill(150), ...Array(1200).fill(300), ...Array(600).fill(100)];
    const heart = [...Array(900).fill(120), ...Array.from({ length: 1200 }, (_, i) => 160 + (i / 1200) * 20), ...Array(600).fill(130)];
    expect(testThresholdHeartRate("ftp20", power, heart)).toBe(170);
    const results = testResults("ftp20", power, undefined, heart);
    expect(results.map((r) => r.label)).toEqual(["FTP", "Threshold HR"]);
    expect(formatTestResult(results.at(-1)!)).toBe("170 bpm");
    expect(testThresholdHeartRate("ftp20", power, [])).toBeUndefined();
    expect(testThresholdHeartRate("ftp20", power, Array(power.length).fill(0))).toBeUndefined();
    expect(testThresholdHeartRate("ramp", power, heart)).toBeUndefined();
  });
});

describe("fitness forecast", () => {
  const ctx = ctxAt();
  const start = cal.startOfWeek(epoch(1_750_000_000));
  const today = cal.addDays(start, 30);
  const day = (offset: number) => cal.addDays(today, offset);
  const history = Array.from({ length: 31 }, (_, k) => {
    const offset = k - 30;
    // Swift's `%` keeps the sign of the dividend, as JavaScript's does.
    return ride(`a${offset}`, addSeconds(day(offset), 3600), { name: "R", tss: 40 + ((offset % 3) + 2) * 25 });
  });
  const session = (offset: number, tss: number, strength = false, status: PlannedSession["status"] = "planned"): PlannedSession => ({
    id: `s${offset}${strength}`,
    date: day(offset),
    kind: strength ? { strength: { templateID: "core" } } : { ride: { templateID: "endurance", variant: "indoor" } },
    plannedTSS: tss,
    durationMinutes: 60,
    status,
    isKey: false,
  });
  const plan = (sessions: PlannedSession[]): TrainingPlan => {
    const monday = cal.startOfWeek(today);
    const weeks = [0, 1, 2].map((offset) => {
      const s = cal.addDays(monday, 7 * offset);
      const e = addSeconds(s, 7 * 86_400);
      return {
        start: s,
        phase: "base" as const,
        cycle: 1,
        weekInCycle: offset + 1,
        targetTSS: 0,
        sessions: sessions.filter((x) => x.date >= s && x.date < e),
      };
    });
    return { id: "plan", anchor: monday, weeks, updatedAt: today };
  };
  const actuals = (end: string, extra: Activity[] = [], fatigueDays = 7): FitnessPoint[] =>
    fitnessSeries(ctx, [...history, ...extra], start, end, { fatigueDays });
  const sessions = [session(2, 90), session(3, 30, true), session(5, 120), session(9, 70)];

  it("forecastStartsAtTodaysPoint", () => {
    const point = actuals(today).at(-1)!;
    const forecast = fitnessForecast(ctx, point, plan(sessions));
    expect(forecast[0]).toEqual(point);
    expect(cal.isSameDay(forecast.at(-1)!.date, cal.addDays(cal.startOfWeek(today), 20))).toBe(true);
  });

  it("forecastMatchesTheSeriesOnceThePlanIsRidden", () => {
    for (const fatigueDays of [7, 4]) {
      const point = actuals(today, [], fatigueDays).at(-1)!;
      const planned = [...sessions, session(0, 50)];
      const forecast = fitnessForecast(ctx, point, plan(planned), undefined, fatigueDays);
      expect(forecast[0]!.form).toBe(point.form);
      const ridden = planned.map((s) => ({
        ...ride(s.id, addSeconds(s.date, 7200), { tss: s.plannedTSS }),
        sport: "ride" in s.kind ? ("ride" as const) : ("strength" as const),
      }));
      const actual = actuals(forecast.at(-1)!.date, ridden, fatigueDays).slice(-forecast.length);
      forecast.forEach((projected, i) => {
        const real = actual[i]!;
        expect(cal.isSameDay(projected.date, real.date)).toBe(true);
        expect(Math.abs(projected.fitness - real.fitness)).toBeLessThan(1e-9);
        expect(Math.abs(projected.fatigue - real.fatigue)).toBeLessThan(1e-9);
        expect(Math.abs(projected.form - real.form)).toBeLessThan(1e-9);
      });
    }
  });

  it("forecastFollowsThePlanWhenItChanges", () => {
    const point = actuals(today).at(-1)!;
    const full = fitnessForecast(ctx, point, plan(sessions)).at(-1)!;
    const skipped = sessions.map((s, i) => (i === 2 ? { ...s, status: "skipped" as const } : s));
    const lighter = fitnessForecast(ctx, point, plan(skipped)).at(-1)!;
    const rest = fitnessForecast(ctx, point, plan([]));
    expect(lighter.fitness).toBeLessThan(full.fitness);
    for (let i = 1; i < rest.length; i++) {
      expect(rest[i]!.fitness).toBeLessThan(rest[i - 1]!.fitness);
      expect(rest[i]!.tss).toBe(0);
    }
  });

  it("strengthCountsAndSkippedOrPastSessionsDont", () => {
    const load = plannedLoad(ctx, plan([session(3, 30, true), session(4, 80, false, "skipped"), session(-1, 60)]), today);
    expect([...load.entries()]).toEqual([[day(3), 30]]);
  });

  it("noPlanAheadMeansNoForecast", () => {
    const point = actuals(today).at(-1)!;
    expect(fitnessForecast(ctx, point, { id: "plan", anchor: start, weeks: [], updatedAt: start })).toEqual([]);
  });
});

describe("critical power and eFTP", () => {
  it("meanMaxFindsBestWindow", () => {
    const power = Array(1200).fill(150);
    for (let i = 300; i < 600; i++) power[i] = 320;
    const curve = meanMax(power);
    expect(curve["300"]).toBe(320);
    expect(curve["1"]).toBe(320);
    expect(curve["1200"]!).toBeLessThan(320);
    expect(curve["1800"]).toBeUndefined();
  });

  it("criticalPowerRecoversModelParameters", () => {
    const cp = 280;
    const wPrime = 20_000;
    const curve = Object.fromEntries([180, 300, 600, 900, 1200].map((d) => [String(d), cp + wPrime / d]));
    const estimate = estimateCriticalPower(curve);
    expect(estimate.method).toBe("criticalPower");
    expect(Math.abs(estimate.criticalPower - cp)).toBeLessThan(1);
    expect(Math.abs(estimate.wPrime - wPrime)).toBeLessThan(200);
    expect(estimate.eFTP).toBe(Math.round(cp * 0.95));
  });

  it("criticalPowerFallsBackToTwentyMinutes", () => {
    expect(estimateCriticalPower({ "1200": 300 }).method).toBe("twentyMinute");
    expect(estimateCriticalPower({ "1200": 300 }).eFTP).toBe(279);
    expect(estimateCriticalPower({}).method).toBe("insufficientData");
  });

  it("fixturesGiveARealisticEFTP", () => {
    const activities = fixture("activities-summer");
    const now = "2026-08-12T07:00:00Z";
    const estimate = estimateCriticalPower(curveSince(activities, addSeconds(now, -90 * 86_400)));
    expect(estimate.eFTP).toBeGreaterThan(230);
    expect(estimate.eFTP).toBeLessThan(300);
  });

  const now = epoch(1_780_000_000);
  const cp = 280;
  const wPrime = 18_000;
  const curve = (durations: number[], scale = 1) =>
    Object.fromEntries(durations.map((d) => [String(d), (cp + wPrime / d) * scale]));
  const riding = (daysAgo: number, c: Record<string, number>) =>
    ride(`r${daysAgo}`, addSeconds(now, -daysAgo * 86_400), { tss: 60, meanMax: c });

  it("aFitWithoutAnEffortOfTwelveMinutesIsNotTrusted", () => {
    expect(estimateCriticalPower(curve([180, 240, 300, 420, 600])).method).toBe("insufficientData");
    expect(estimateCriticalPower(curve([180, 240, 300, 420, 600, 1200])).method).toBe("criticalPower");
    const withTwelve = estimateCriticalPower(curve([180, 300, 720]));
    expect(withTwelve.method).toBe("criticalPower");
    expect(Math.abs(withTwelve.criticalPower - cp)).toBeLessThan(1);
  });

  it("ageingHardEffortsLowerTheConfidence", () => {
    const ctx = ctxAt(now);
    const all = [180, 300, 720, 1200];
    const fresh = estimateCriticalPowerFrom(ctx, [riding(70, curve(all)), riding(10, curve(all, 0.97))]);
    expect(fresh.confidence).toBe("good");
    expect(fresh.lastHardEffortDaysAgo).toBe(10);
    expect(confidenceNote(fresh)).toBeUndefined();
    const easy = curve(all, 0.75);
    const aging = estimateCriticalPowerFrom(ctx, [riding(42, curve(all)), riding(5, easy)]);
    expect(aging.method).toBe("criticalPower");
    expect(aging.confidence).toBe("lowered");
    expect(aging.lastHardEffortDaysAgo).toBe(42);
    const stale = estimateCriticalPowerFrom(ctx, [riding(70, curve(all)), riding(3, easy)]);
    expect(confidenceNote(aging)).toBe("Last hard effort 6 weeks ago, so it may read low");
    expect(stale.confidence).toBe("low");
    expect(confidenceNote(stale)).toBe("Last hard effort 10 weeks ago, so it may read well low");
    expect(stale.eFTP).toBe(aging.eFTP);
  });

  it("powerZonesAreContiguous", () => {
    for (let i = 1; i < POWER_ZONES.length; i++) expect(POWER_ZONES[i - 1]!.upper).toBe(POWER_ZONES[i]!.lower);
    expect(powerZone(0.9).name).toBe("Tempo");
    expect(powerZone(0.91).name).toBe("Threshold");
    expect(zoneWatts(POWER_ZONES[1]!, 250)).toEqual([140, 189]);
  });

  it("testsTurnPowerIntoResults", () => {
    const twenty = [...Array(600).fill(150), ...Array(1200).fill(300), ...Array(300).fill(100)];
    expect(testFTP("ftp20", twenty)).toBe(279);
    const ramp = Array.from({ length: 600 }, (_, i) => 150 + Math.trunc(i / 60) * 20);
    expect(testFTP("ramp", ramp)).toBe(248);
    const durability = [...Array(720).fill(320), ...Array(3600).fill(180), ...Array(720).fill(288)];
    const results = testResults("aerobicDurability", durability);
    expect(results.find((r) => r.label === "Durability")?.percent).toBe(90);
    expect(results.find((r) => r.label === "Durability")?.note).toBeUndefined();
    const flat = [...Array(720).fill(300), ...Array(3600).fill(180), ...Array(720).fill(296)];
    const steady = testResults("aerobicDurability", flat, 70);
    expect(steady.find((r) => r.label === "Durability")?.note).toBeDefined();
    const perKilo = Math.round((300 * 720 + 180 * 3600) / 1000 / 70);
    expect(steady.find((r) => r.label === "Work before")?.value).toBe(`${perKilo} kJ/kg`);
    expect(testResults("warmup", twenty)).toEqual([]);
    expect(formatTestResult(testResults("ftp20", twenty)[0]!)).toBe("279 W ± 14");
    const cpRide = [...Array(180).fill(360), ...Array(1200).fill(100), ...Array(720).fill(300)];
    expect(testFTP("criticalPower", cpRide)).toBe(Math.round(280 * 0.95));
    expect(isRealFTPChange(250, 245)).toBe(false);
    expect(isRealFTPChange(260, 245)).toBe(true);
  });
});
