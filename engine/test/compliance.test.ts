// Scoring imported rides against their workout (spec/engine/ride-simulation.md), ported from ImportedComplianceTests.
import { describe, expect, it } from "vitest";
import {
  type Activity,
  bestOffset,
  bundledLibrary,
  complianceHits,
  complianceScore,
  intervalIsHit,
  isLoadAsPlanned,
  resolvedIntervals,
  scoreImported,
  targetAt,
  tss,
} from "../src/index";

const template = bundledLibrary().template("vo2-5x4")!;

/** A Strava ride: `before` s to the start at 150 W, the workout at `share` of each target (the last interval faded), 10 min home. */
function ride(before: number, share: number, fadeLast = 1): Activity {
  const intervals = resolvedIntervals(template, 250, "indoor");
  const lastWork = intervals.filter((i) => i.kind === "interval").at(-1)?.index;
  const power: number[] = new Array(before).fill(150);
  for (const i of intervals) {
    const fade = i.index === lastWork ? fadeLast : 1;
    for (let o = 0; o < i.durationSec; o++) power.push(targetAt(i, o) * share * fade);
  }
  power.push(...new Array(600).fill(120));
  return {
    id: "strava-1",
    source: "strava",
    name: "Morning Ride",
    sport: "ride",
    startDate: "2026-12-29T08:00:00Z",
    durationSec: power.length,
    laps: [],
    streams: { time: power.map((_, k) => k), power },
  } as Activity;
}

describe("imported compliance", () => {
  it("finds the workout inside an imported ride and scores it like a ride in Zephyr", () => {
    const activity = ride(903, 1.02);
    const targets = resolvedIntervals(template, 250, "indoor").flatMap((i) => Array.from({ length: i.durationSec }, (_, o) => targetAt(i, o)));
    expect(bestOffset(activity.streams!.power!, targets)).toBe(903);
    const c = scoreImported(activity, template, "indoor", 250, tss(template, "indoor"))!;
    const work = resolvedIntervals(template, 250, "indoor").filter((i) => i.kind === "interval").length;
    expect(c.intervals).toHaveLength(work);
    expect(complianceHits(c)).toBe(work);
    expect(isLoadAsPlanned(c)).toBe(true);
    expect(complianceScore(c)!).toBeGreaterThan(0.95);
  });

  it("shows a faded last interval as missed", () => {
    const c = scoreImported(ride(300, 1, 0.75), template, "indoor", 250)!;
    expect(complianceHits(c)).toBe(c.intervals.length - 1);
    expect(intervalIsHit(c.intervals.at(-1)!)).toBe(false);
  });

  it("doesn't score a ride without power, one under half the workout, or one already scored", () => {
    const noPower = ride(0, 1);
    delete noPower.streams!.power;
    expect(scoreImported(noPower, template, "indoor", 250)).toBeUndefined();
    const short = { ...ride(0, 1), durationSec: 300, streams: { time: [...Array(300).keys()], power: new Array(300).fill(200) } };
    expect(scoreImported(short, template, "indoor", 250)).toBeUndefined();
    expect(scoreImported({ ...ride(0, 1), compliance: { intervals: [], timeInZone: {} } }, template, "indoor", 250)).toBeUndefined();
  });
});
