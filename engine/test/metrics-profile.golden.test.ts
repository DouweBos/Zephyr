// Parity with ZephyrKit's rider profile, training summary and chart series (Golden/ProfileGoldenTests.swift).
import { describe, it } from "vitest";
import {
  type Activity,
  assessRiderProfile,
  assessRiderProfileFromBests,
  bundledLibrary,
  dimensionScore,
  fitnessTrend,
  hasHeartRate,
  planStreak,
  powerRecords,
  type RiderProfile,
  SERIES_KINDS,
  seriesKinds,
  seriesPoints,
  seriesSummary,
  summaryTotals,
  sustainedRiderType,
  timeInHeartRateZones,
  timeInZones,
  TREND_HEADLINES,
} from "../src/index";
import { expectParity, loadGolden } from "./support/golden";
import { fixture } from "./support/metrics";

const orNone = <T>(v: T | null | undefined): T | undefined => (v === null ? undefined : v);
const shown = (p: RiderProfile) => ({ ...p, scores: p.scores.map((s) => ({ ...s, score: dimensionScore(s) })) });

describe("metrics profile parity", () => {
  it("reads the rider profile", () => {
    const file = loadGolden("metrics/rider-profile");
    for (const c of file.cases) {
      const i = c.input;
      if (c.name === "sustained") expectParity(i.riders.map((r: any) => sustainedRiderType(r.ftp, r.kg, r.sex)), c);
      else if (c.name.startsWith("bests"))
        expectParity(shown(assessRiderProfileFromBests(i.bests, i.weightKg, orNone(i.ftp), i.now, orNone(i.sex), orNone(i.handSetFTP))), c);
      else expectParity(shown(assessRiderProfile(i.activities ?? fixture(i.fixture), i.weightKg, orNone(i.ftp), i.now)), c);
    }
  });

  it("sums the training summary", () => {
    const file = loadGolden("metrics/summary");
    const steps = bundledLibrary().template("ss-3x12")!.steps;
    for (const c of file.cases) {
      const i = c.input;
      if (c.name.startsWith("trend")) {
        const trend = fitnessTrend(i.points, i.days);
        expectParity(
          {
            trend: trend && { ...trend, headline: TREND_HEADLINES[trend.direction] },
            streak: planStreak(i.weeks.map(([planned, done]: number[]) => ({ planned: planned!, done: done! }))),
          },
          c,
        );
        continue;
      }
      const planned = new Set<string>(i.planned);
      const activities: Activity[] = i.activities;
      expectParity(
        {
          totals: summaryTotals(activities, i.from, i.to),
          zones: timeInZones(activities, i.ftp, (a) => (planned.has(a.id) ? steps : undefined)),
          heartZones: timeInHeartRateZones(activities, i.threshold),
          records: powerRecords(activities, i.since).map((r) => [r.seconds, r.watts, r.previous]),
          hasHeartRate: activities.map(hasHeartRate),
        },
        c,
      );
    }
  });

  it("draws activity series", () => {
    const file = loadGolden("metrics/series");
    for (const c of file.cases) {
      const i = c.input;
      const streams = i.fixture ? fixture(i.fixture).find((a) => a.id === i.id)!.streams : i.streams;
      expectParity(
        {
          kinds: seriesKinds(streams),
          points: streams && Object.fromEntries(SERIES_KINDS.map((k) => [k, seriesPoints(k, streams, i.maxPoints).map((p) => [p.second, p.value])])),
          summary: streams && Object.fromEntries(SERIES_KINDS.map((k) => {
            const s = seriesSummary(k, streams);
            return [k, s ? [s.average, s.max] : null];
          })),
        },
        c,
      );
    }
  });
});
