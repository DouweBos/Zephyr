// Readiness rules (spec/engine/readiness.md), ported from DashboardTests.swift, HealthReadinessTests.swift,
// ReadinessSignalsTests.swift, PlanBreakTests.swift and SyncedHealthTests.swift.
import { describe, expect, it } from "vitest";
import {
  addSeconds,
  assessHealth,
  assessReadiness,
  checkIn,
  FEELING,
  FEELING_POINTS,
  feelingOn,
  fitnessSeries,
  type FitnessPoint,
  HEALTH_MARKER_KINDS,
  type HealthMarker,
  healthMarkers,
  healthMarkersOn,
  type HealthReadings,
  hrvSources,
  isStrain,
  markerDetail,
  preferredHRVSource,
  READINESS,
  readinessHealthFactor,
  readinessHealthFactors,
  readinessSource,
  recordHealth,
  recordSoreness,
  SORENESS,
  SORENESS_POINTS,
  SORENESSES,
  sorenessOn,
  syncedHealth,
  syncedHealthIsCurrent,
  syncedWeekLatest,
  syncedWeekStrainDays,
  syncedWeekSyncedDays,
} from "../src/index";
import { fixture } from "./support/metrics";
import { cal, ctxAt, epoch, profile, ride } from "./support/rules";

const ctx = ctxAt();

describe("readiness from load and check-ins", () => {
  const start = epoch(1_767_000_000);
  const series = (daily: number[]): FitnessPoint[] => {
    const activities = daily.flatMap((tss, day) => (tss > 0 ? [ride(`d${day}`, addSeconds(start, day * 86_400 + 3600), { tss })] : []));
    return fitnessSeries(ctx, activities, start, addSeconds(start, (daily.length - 1) * 86_400), { initialFitness: 50, initialFatigue: 50 });
  };
  const restedDays = [...Array(40).fill(50), 0, 0, 0, 0];

  it("readinessIsHighWhenRestedAndLowAfterABigBlock", () => {
    const rested = assessReadiness(series(restedDays))!;
    expect(rested.level).toBe("ready");
    expect(rested.score).toBeGreaterThanOrEqual(70);
    const cooked = assessReadiness(series([...Array(30).fill(50), ...Array(7).fill(140), 0]))!;
    expect(cooked.level).toBe("recover");
    expect(cooked.factors.some((f) => f.title === "Load spike")).toBe(false);
    expect(cooked.factors.some((f) => f.title === "Days in a row")).toBe(true);
  });

  it("feelingMovesReadinessMoreThanGoodForm", () => {
    const rested = series(restedDays);
    const fine = assessReadiness(rested)!;
    const awful = assessReadiness(rested, FEELING.awful)!;
    const great = assessReadiness(rested, FEELING.great)!;
    expect(awful.score).toBe(fine.score - 25);
    expect(awful.level).not.toBe("ready");
    expect(great.score).toBeGreaterThan(fine.score);
    expect(awful.factors.some((f) => f.title === "Feeling" && f.detail === "Awful")).toBe(true);
  });

  it("checkInsSyncInTheProfileAndExpire", () => {
    const today = addSeconds(start, 20 * 86_400);
    let p = profile();
    p = checkIn(ctx, p, FEELING.tired, start);
    p = checkIn(ctx, p, FEELING.good, today);
    expect(feelingOn(ctx, p, today)).toBe(FEELING.good);
    expect(feelingOn(ctx, p, start)).toBeUndefined();
  });

  it("readinessNeedsHistory", () => {
    expect(assessReadiness(series([50, 50, 50]))).toBeUndefined();
  });
});

const today = cal.startOfDay(epoch(1_780_000_000));
const day = (back: number, hour = 6) => addSeconds(cal.addDays(today, -back), hour * 3600);

/** HealthReadinessTests.readings: `days` of readings ending today, alternating ±wobble; `recent` overrides the last week. */
function readings(
  o: { days?: number; hrv?: number; resting?: number; sleep?: number; wobble?: number; recent?: [number?, number?, number?] } = {},
): HealthReadings {
  const { days = 60, hrv = 60, resting = 50, sleep = 7.5, wobble = 0.04, recent = [] } = o;
  const result: HealthReadings = { hrv: [], restingHeartRate: [], sleep: [] };
  for (let back = 0; back < days; back++) {
    const sign = back % 2 === 0 ? 1 : -1;
    const isRecent = back < 7;
    result.hrv.push({ date: day(back), value: (isRecent ? (recent[0] ?? hrv) : hrv) * (1 + sign * wobble) });
    result.restingHeartRate.push({ date: day(back), value: (isRecent ? (recent[1] ?? resting) : resting) + sign });
    const hours = back === 0 ? (recent[2] ?? sleep) : sleep;
    result.sleep.push({ date: day(back, 7), asleep: (hours + (back === 0 ? 0 : sign * 0.25)) * 3600 });
  }
  return result;
}

function rested(): FitnessPoint[] {
  const start = cal.addDays(today, -43);
  const activities = Array.from({ length: 40 }, (_, n) => ride(`d${n}`, addSeconds(start, n * 86_400 + 3600), { tss: 50 }));
  return fitnessSeries(ctx, activities, start, today, { initialFitness: 50, initialFatigue: 50 });
}

const markersOf = (r: HealthReadings, opts: { source?: string } = {}) => healthMarkers(ctx, r, today, new Set(), opts.source);
const sleepOf = (r: HealthReadings) => markersOf(r).find((m) => m.kind === "sleep")!;
const daysTo = (d: string) => cal.daysBetween(d, today);

describe("readiness with Health", () => {
  it("aLowHRVWeekLowersReadiness", () => {
    const end = cal.startOfDay("2026-08-12T07:00:00Z");
    const markers = healthMarkers(ctx, fixture<HealthReadings>("health-summer"), end);
    const hrv = markers.find((m) => m.kind === "hrv")!;
    expect(hrv.status).toBe("low");
    expect(hrv.value).toBeLessThan(hrv.normalLow);
    const without = assessReadiness(rested())!;
    const withHealth = assessReadiness(rested(), undefined, undefined, markers)!;
    expect(withHealth.score).toBe(without.score + READINESS.lowHRV);
    expect(withHealth.factors.some((f) => f.title === "HRV" && f.points === READINESS.lowHRV && f.detail.includes("normal"))).toBe(true);
    expect(readinessSource(withHealth)).toBe("From your training load and Health");
  });

  it("markersInTheirNormalRangeShowButAddNothing", () => {
    const markers = markersOf(readings());
    expect(new Set(markers.map((m) => m.kind))).toEqual(new Set(HEALTH_MARKER_KINDS));
    expect(markers.every((m) => m.status === "normal")).toBe(true);
    const without = assessReadiness(rested(), FEELING.good)!;
    const withHealth = assessReadiness(rested(), FEELING.good, undefined, markers)!;
    expect(withHealth.score).toBe(without.score);
    expect(withHealth.factors.filter((f) => f.points === 0).map((f) => f.title).sort()).toEqual(["HRV", "Resting HR", "Sleep"]);
    expect(readinessSource(withHealth)).toBe("From your training load, how you feel and Health");
  });

  it("onlyTheStrainSideOfNormalCounts", () => {
    const strained = markersOf(readings({ recent: [40, 56, 5.5] }));
    expect(strained.map((m) => m.status)).toEqual(["low", "high", "low"]);
    const base = assessReadiness(rested())!;
    const all = assessReadiness(rested(), undefined, undefined, strained)!;
    expect(all.score).toBe(base.score + READINESS.lowHRV + READINESS.raisedRestingHR + READINESS.shortSleep);
    expect(-(READINESS.lowHRV + READINESS.raisedRestingHR + READINESS.shortSleep)).toBeLessThan(-FEELING_POINTS[FEELING.awful]);
    const fresh = markersOf(readings({ recent: [80, 44, 9.5] }));
    expect(fresh.map((m) => m.status)).toEqual(["high", "low", "high"]);
    expect(assessReadiness(rested(), undefined, undefined, fresh)!.score).toBe(base.score);
  });

  it("aMarkerWaitsForTwoWeeksOfBaselineAndRecentReadings", () => {
    const short = assessHealth(ctx, readings({ days: 12 }), today);
    expect(short.hrv).toEqual({ state: "learning", days: 12 });
    expect(short.sleep).toEqual({ state: "learning", days: 12 });
    expect(markersOf(readings({ days: 12 }))).toEqual([]);
    const stale = readings();
    stale.hrv = stale.hrv.filter((s) => !(daysTo(s.date) < 5));
    stale.sleep = stale.sleep.filter((s) => daysTo(s.date) !== 0);
    const assessed = assessHealth(ctx, stale, today);
    expect(assessed.hrv.state).toBe("notRecent");
    expect(assessed.sleep.state).toBe("notRecent");
    expect(assessed.restingHeartRate.state).toBe("ready");
  });

  it("withoutHealthDataReadinessIsTheCheckInAlone", () => {
    const empty: HealthReadings = { hrv: [], restingHeartRate: [], sleep: [] };
    const assessed = assessHealth(ctx, empty, today);
    expect(HEALTH_MARKER_KINDS.every((k) => assessed[k].state === "noData")).toBe(true);
    const alone = assessReadiness(rested(), FEELING.tired)!;
    const none = assessReadiness(rested(), FEELING.tired, undefined, markersOf(empty))!;
    expect(none).toEqual(alone);
    expect(readinessSource(alone)).toBe("From your training load and how you feel");
  });

  it("hrvPrefersTheNightAndMorningOverDaytimeReadings", () => {
    const data = readings();
    for (let back = 0; back < 7; back++) data.hrv.push({ date: day(back, 16), value: 20 });
    expect(markersOf(data).find((m) => m.kind === "hrv")?.status).toBe("normal");
  });

  it("sixHoursOrLessIsShortWhateverTheRidersNormal", () => {
    const night = (hours: number) => sleepOf(readings({ sleep: 6.2, recent: [undefined, undefined, hours] }));
    expect(night(6.2).status).toBe("normal");
    expect(night(6.0).status).toBe("low");
    expect(isStrain(night(6.0))).toBe(true);
  });

  it("sleepStagesCarryThroughWhenRecorded", () => {
    const data = readings();
    data.sleep = data.sleep.filter((s) => daysTo(s.date) !== 0);
    data.sleep.push({ date: day(0, 7), asleep: 7.5 * 3600, deep: 3600, rem: 1.5 * 3600 });
    const sleep = sleepOf(data);
    expect(sleep.deep).toBe(1);
    expect(sleep.rem).toBe(1.5);
    expect(sleepOf(readings()).deep).toBeUndefined();
  });

  it("healthSyncsInTheProfileAsADailySummaryAndExpires", () => {
    const end = cal.startOfDay("2026-08-12T07:00:00Z");
    const markers = healthMarkers(ctx, fixture<HealthReadings>("health-summer"), end);
    let p = profile();
    const first = recordHealth(ctx, p, markers, cal.addDays(end, -20));
    const second = recordHealth(ctx, first.profile, markers, end);
    const again = recordHealth(ctx, second.profile, markers, end);
    expect(first.changed && second.changed && !again.changed).toBe(true);
    p = again.profile;
    expect(Object.keys(p.health!).length).toBe(1);
    expect(healthMarkersOn(ctx, p, end)).toEqual(markers);
    const synced = JSON.parse(JSON.stringify(p));
    expect(healthMarkersOn(ctx, synced, end)).toEqual(markers);
    const cleared = recordHealth(ctx, p, [], end);
    expect(cleared.changed).toBe(true);
    expect(cleared.profile.health).toBeUndefined();
  });
});

describe("readiness signals", () => {
  it("aboveNormalHRVCountsOnlyWithRaisedRestingHROrAPoorCheckIn", () => {
    const high = markersOf(readings({ recent: [80] }));
    expect(high.find((m) => m.kind === "hrv")?.status).toBe("high");
    const hrvPoints = (r: ReturnType<typeof assessReadiness>) => r!.factors.find((f) => f.title === "HRV")?.points;
    expect(hrvPoints(assessReadiness(rested(), FEELING.good, undefined, high))).toBe(0);
    const raised = markersOf(readings({ recent: [80, 56] }));
    expect(hrvPoints(assessReadiness(rested(), undefined, undefined, raised))).toBe(READINESS.lowHRV);
    expect(hrvPoints(assessReadiness(rested(), FEELING.tired, undefined, high))).toBe(READINESS.lowHRV);
    expect(hrvPoints(assessReadiness(rested(), undefined, SORENESS.sore, high))).toBe(READINESS.lowHRV);
  });

  it("theHRVBaselineUsesThePreferredSourceOnly", () => {
    const data: HealthReadings = { hrv: [], restingHeartRate: [], sleep: [] };
    for (let back = 0; back < 60; back++) data.hrv.push({ date: day(back), value: back % 2 === 0 ? 62 : 58, source: "Watch" });
    for (let back = 0; back < 5; back++) data.hrv.push({ date: day(back, 3), value: 45, source: "Ring" });
    data.hrv.push({ date: day(0, 8), value: 44, source: "Ring" });
    expect(hrvSources(data)).toEqual(["Ring", "Watch"]);
    expect(preferredHRVSource(data)).toBe("Ring");
    expect(assessHealth(ctx, data, today).hrv).toEqual({ state: "learning", days: 5 });
    const watch = markersOf(data, { source: "Watch" }).find((m) => m.kind === "hrv")!;
    expect(watch.status).toBe("normal");
    expect(watch.source).toBe("Watch");
    expect(preferredHRVSource(data, "Band")).toBe("Ring");
  });

  it("sleepUnderSevenHoursCountsAndShortNightsInARowWeighMore", () => {
    const nights = (last: number): HealthReadings => ({
      hrv: [],
      restingHeartRate: [],
      sleep: Array.from({ length: 40 }, (_, b) => ({ date: day(b, 7), asleep: (b === 0 ? last : 7) * 3600 })),
    });
    const one = sleepOf(nights(6.8));
    expect(one.status).toBe("normal");
    expect(isStrain(one)).toBe(true);
    expect(one.shortNights).toBe(1);
    expect(readinessHealthFactor(one).points).toBe(READINESS.shortishSleep);
    expect(readinessHealthFactor(sleepOf(nights(7.1))).points).toBe(0);
    const habitual = sleepOf(readings({ sleep: 6.6, recent: [undefined, undefined, 6.5] }));
    expect(habitual.status).toBe("normal");
    expect(habitual.shortNights ?? 0).toBeGreaterThan(4);
    expect(readinessHealthFactor(habitual).points).toBe(READINESS.shortishSleep + READINESS.shortNightsExtraCap);
    const run = readings({ sleep: 7.6 });
    run.sleep = run.sleep.filter((s) => !(daysTo(s.date) < 3));
    for (let back = 0; back < 3; back++) run.sleep.push({ date: day(back, 7), asleep: 6.5 * 3600 });
    const three = sleepOf(run);
    expect(three.shortNights).toBe(3);
    expect(markerDetail(three).endsWith("3 short nights")).toBe(true);
    expect(readinessHealthFactor(three).points).toBe(READINESS.shortSleep + 2 * READINESS.shortNightInARow);
  });

  it("healthTogetherNeverOutweighsFeelingAwful", () => {
    const run = readings({ recent: [40, 56] });
    run.sleep = run.sleep.filter((s) => !(daysTo(s.date) < 6));
    for (let back = 0; back < 6; back++) run.sleep.push({ date: day(back, 7), asleep: 5 * 3600 });
    const total = readinessHealthFactors(markersOf(run)).reduce((a, f) => a + f.points, 0);
    expect(total).toBe(READINESS.healthCap);
    expect(-total).toBeLessThan(-FEELING_POINTS[FEELING.awful]);
  });

  it("sorenessCountsBesideTheCheckInAndSyncs", () => {
    const without = assessReadiness(rested(), FEELING.okay)!;
    const sore = assessReadiness(rested(), FEELING.okay, SORENESS.verySore)!;
    expect(sore.score).toBe(without.score + SORENESS_POINTS[SORENESS.verySore]);
    expect(sore.factors.some((f) => f.title === "Soreness" && f.detail === "Very sore")).toBe(true);
    const points = SORENESSES.map((s) => SORENESS_POINTS[s]);
    expect(points).toEqual([...points].sort((a, b) => b - a));
    expect(-SORENESS_POINTS[SORENESS.verySore]).toBeLessThan(-FEELING_POINTS[FEELING.awful]);
    expect(readinessSource(assessReadiness(rested(), undefined, SORENESS.light)!)).toBe("From your training load and how you feel");
    let p = profile();
    p = recordSoreness(ctx, p, SORENESS.sore, day(20));
    p = recordSoreness(ctx, p, SORENESS.light, today);
    expect(Object.keys(p.soreness!).length).toBe(1);
    expect(sorenessOn(ctx, JSON.parse(JSON.stringify(p)), today)).toBe(SORENESS.light);
  });

  it("readinessLeavesMarkedDaysOutOfItsBaseline", () => {
    const monday = cal.startOfWeek(epoch(1_767_000_000));
    const now = addSeconds(monday, 8 * 3600);
    const sick = new Set(Array.from({ length: 10 }, (_, k) => cal.day(cal.addDays(monday, -(k + 10)))));
    const samples = Array.from({ length: 35 }, (_, back) => ({
      date: cal.addDays(now, -back),
      value: back >= 10 && back < 20 ? 30 : 60 + (back % 3),
    }));
    const data: HealthReadings = { hrv: samples, restingHeartRate: [], sleep: [] };
    const counted = assessHealth(ctx, data, now).hrv as { marker: HealthMarker };
    const excluded = assessHealth(ctx, data, now, sick).hrv as { marker: HealthMarker };
    expect(excluded.marker.normalLow).toBeGreaterThan(counted.marker.normalLow);
    expect(excluded.marker.normalLow).toBeGreaterThan(55);
  });

  it("theMacSeesEachMarkersWeekAndWhenItLastCame", () => {
    const now = "2026-12-29T08:00:00Z";
    const marker = (low: boolean): HealthMarker => ({ kind: "hrv", value: low ? 45 : 58, normalLow: 52, normalHigh: 64, status: low ? "low" : "normal" });
    let p = profile();
    expect(syncedHealth(ctx, p, now).lastSynced).toBeUndefined();
    for (let back = 1; back <= 4; back++) p = recordHealth(ctx, p, [marker(back <= 2)], cal.addDays(now, -back)).profile;
    const synced = syncedHealth(ctx, p, now);
    const yesterday = cal.addDays(cal.startOfDay(now), -1);
    expect(synced.lastSynced).toBe(yesterday);
    expect(syncedHealthIsCurrent(ctx, synced, now)).toBe(false);
    const hrv = synced.weeks.find((w) => w.kind === "hrv")!;
    expect(hrv.days.length).toBe(7);
    expect(hrv.days.at(-1)!.marker).toBeUndefined();
    expect(syncedWeekSyncedDays(hrv)).toBe(4);
    expect(syncedWeekStrainDays(hrv)).toBe(2);
    expect(syncedWeekLatest(hrv)?.day).toBe(yesterday);
    expect(syncedWeekLatest(synced.weeks.find((w) => w.kind === "sleep")!)).toBeUndefined();
    p = recordHealth(ctx, p, [marker(false)], now).profile;
    expect(syncedHealthIsCurrent(ctx, syncedHealth(ctx, p, now), now)).toBe(true);
  });
});
