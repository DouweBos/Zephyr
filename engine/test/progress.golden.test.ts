// Parity with ZephyrKit's progression (Golden/ProgressGoldenTests.swift).
import { describe, it } from "vitest";
import {
  bestStreak,
  computeProgression,
  currentStreak,
  garageCount,
  garageItemSymbol,
  garageItemTitle,
  garageUnlocked,
  GARAGE_SCHEDULE,
  type Level,
  levelFor,
  levelProgress,
  levelThreshold,
  minutesShortOfNextLevel,
  nextGarageUnlock,
  type Progression,
  progressMoment,
  STREAK_LENGTHS,
  streakDays,
  streakMilestones,
  type World,
  xpToNext,
} from "../src/index";
import { bridged, expectParity, type GoldenCase, goldenContext, loadGolden } from "./support/golden";
import { fixture } from "./support/metrics";

const levelFacts = (l: Level) => ({ ...l, progress: levelProgress(l), xpToNext: xpToNext(l) });

const progressionFacts = (p: Progression) => ({
  awards: p.awards,
  level: levelFacts(p.level),
  achievements: p.achievements,
  routeBadges: p.routeBadges,
  streak: p.streak,
  bestStreak: p.bestStreak,
  shortLevel: levelFacts(minutesShortOfNextLevel(p, 30).level),
});

const world = (input: unknown): World => (input === "aeolia" ? bridged : (input as World));

// `Int.formatted()` groups digits in the writer's locale; the engine groups with commas.
function commaGrouped(value: unknown): unknown {
  if (typeof value === "string") return value.replace(/(\d)[.\u00a0\u202f](\d{3})(?!\d)/g, "$1,$2");
  if (Array.isArray(value)) return value.map(commaGrouped);
  if (value && typeof value === "object") {
    return Object.fromEntries(Object.entries(value).map(([k, v]) => [k, commaGrouped(v)]));
  }
  return value;
}

const parity = (actual: unknown, c: GoldenCase) => expectParity(actual, { ...c, output: commaGrouped(c.output) });

describe("progression parity", () => {
  it("levels and garage unlocks", () => {
    const file = loadGolden("progress/rules");
    for (const c of file.cases) {
      if (c.name === "levels") {
        parity({ thresholds: Array.from({ length: 53 }, (_, n) => levelThreshold(n)), levels: c.input.xp.map((x: number) => levelFacts(levelFor(x))) }, c);
      } else {
        parity(
          {
            schedule: GARAGE_SCHEDULE.map((e) => ({ level: e.level, title: garageItemTitle(e.item), symbol: garageItemSymbol(e.item) })),
            unlocked: c.input.pairs.map(([a, b]: number[]) => garageUnlocked(a!, b!).map(garageItemTitle)),
            next: Array.from({ length: 32 }, (_, n) => {
              const next = nextGarageUnlock(n);
              return next && `${next.level} ${garageItemTitle(next.item)}`;
            }),
            count: Array.from({ length: 32 }, (_, n) => [garageCount(n).unlocked, garageCount(n).total]),
          },
          c,
        );
      }
    }
  });

  it("seeded plans and histories, at many dates", () => {
    const file = loadGolden("progress/progressions");
    const ctx = goldenContext(file);
    for (const c of file.cases) {
      const { plan, activities, nows } = c.input;
      const w = world(c.input.world);
      const outputs = nows.map((now: string) => {
        const progression = computeProgression(ctx, activities, plan, now, w);
        const past = activities.filter((a: any) => Date.parse(a.startDate) <= Date.parse(now));
        const last = past.reduce((a: any, b: any) => (a === undefined || Date.parse(b.startDate) > Date.parse(a.startDate) ? b : a), undefined);
        const moment =
          last &&
          progressMoment(progression, computeProgression(ctx, activities.filter((a: any) => a.id !== last.id), plan, now, w), last.id);
        const days = streakDays(ctx, plan, past, now);
        return {
          momentFor: last?.id,
          progression: progressionFacts(progression),
          streak: {
            days,
            current: currentStreak(ctx, days),
            best: bestStreak(ctx, days),
            milestones: Object.fromEntries(STREAK_LENGTHS.map((l) => [String(l), streakMilestones(ctx, days, l)])),
          },
          moment,
        };
      });
      parity(outputs, c);
    }
  });

  it("the fixture rider's histories", () => {
    const file = loadGolden("progress/fixtures");
    const ctx = goldenContext(file);
    for (const c of file.cases) {
      parity(progressionFacts(computeProgression(ctx, fixture(c.input.fixture), c.input.plan, c.input.now, bridged)), c);
    }
  });
});
