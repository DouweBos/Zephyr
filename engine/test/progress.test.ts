// Progression's rules (spec/engine/progression.md), ported from ProgressionTests.swift, AchievementTests.swift and
// EventPlanTests' XP rule, and the ride snapshot and Garage the answer carries.
import { describe, expect, it } from "vitest";
import {
  type Achievement,
  type Activity,
  awardTotal,
  computeProgression,
  GARAGE_SCHEDULE,
  type GarageItem,
  garageItemTitle,
  garageProgress,
  garageUnlocked,
  isGarageUnlocked,
  LEVEL_MAXIMUM,
  leveledUp,
  levelFor,
  levelProgress,
  levelThreshold,
  meanMax,
  nextGarageUnlock,
  type PlannedSession,
  progressionBadge,
  progressMoment,
  progressionAnswer,
  rideProgressSnapshot,
  testFTP,
  testFTPFromCurve,
  type TrainingWeek,
  type World,
  xpAwards,
  xpBonus,
} from "../src/index";
import { addSeconds } from "../src/core/calendar";
import { fixture } from "./support/metrics";
import { cal, ctxAt, epoch } from "./support/rules";

const ctx = ctxAt();
const monday = cal.startOfWeek(epoch(1_767_000_000));
const day = (offset: number, hour = 18) => addSeconds(cal.addDays(monday, offset), hour * 3600);

function ride(id: string, startDate: string, minutes: number, tss: number, compliance?: number): Activity {
  const activity: Activity = { id, source: "zephyr", name: "Ride", sport: "virtualRide", startDate, durationSec: minutes * 60, laps: [], tss };
  if (compliance !== undefined) {
    activity.compliance = {
      intervals: [{ index: 1, seconds: 600, averageWatts: 250 * compliance, targetWatts: 250, allOut: false }],
      loadRatio: 1,
      timeInZone: {},
    };
  }
  return activity;
}

function session(template: string, offset: number, tss: number, done?: string, key = false): PlannedSession {
  const s: PlannedSession = {
    id: `${template}-${offset}-${done ?? "open"}`,
    date: cal.startOfDay(day(offset)),
    kind: { ride: { templateID: template, variant: "indoor" } },
    plannedTSS: tss,
    durationMinutes: 60,
    status: done === undefined ? "planned" : "completed",
    isKey: key,
  };
  if (done !== undefined) s.activityID = done;
  return s;
}

const awards = (activities: Activity[], planned: (a: Activity) => PlannedSession | undefined) => xpAwards(ctx, activities, planned);

describe("ProgressionTests", () => {
  it("timeTrainedEarnsTenXPAMinute", () => {
    const [award] = awards([ride("a", day(0), 60, 50)], () => undefined);
    expect(awardTotal(award!)).toBe(600);
    expect(award!.bonus).toBe("none");
  });

  it("aPlannedSessionWithinItsLoadEarnsHalfAgain", () => {
    const planned = session("rec-60", 0, 50, "a");
    const [award] = awards([ride("a", day(0), 60, 55)], () => planned);
    expect(award!.bonus).toBe("onPlan");
    expect(awardTotal(award!)).toBe(900);
  });

  it("intervalsOnTargetDoubleTheXP", () => {
    const [award] = awards([ride("a", day(0), 60, 80, 0.97)], () => session("vo2-5x4", 0, 80, "a"));
    expect(award!.bonus).toBe("nailed");
    expect(awardTotal(award!)).toBe(1200);
    expect(xpBonus(ride("b", day(0), 60, 80, 0.8), session("vo2-5x4", 0, 80, "b"))).toBe("none");
  });

  it("hammeringARecoveryDayEarnsPlainXPWithNoPenalty", () => {
    const [award] = awards([ride("a", day(0), 60, 90)], () => session("rec-60", 0, 30, "a"));
    expect(award!.bonus).toBe("none");
    expect(awardTotal(award!)).toBe(600);
  });

  it("xpStopsCountingPastFiveHoursADay", () => {
    const result = awards([ride("a", day(0, 7), 240, 200), ride("b", day(0, 14), 120, 100)], () => undefined);
    expect(result.map((a) => a.base)).toEqual([2400, 600]);
  });

  it("levelsCostFiveHundredMoreXPEachToFifty", () => {
    expect(levelThreshold(1)).toBe(0);
    expect(levelThreshold(2)).toBe(1000);
    expect(levelThreshold(3)).toBe(2500);
    expect(levelFor(2499).number).toBe(2);
    expect(levelFor(2500).number).toBe(3);
    expect(Math.abs(levelProgress(levelFor(1750)) - 0.5)).toBeLessThan(0.001);
    expect(levelFor(10_000_000).number).toBe(LEVEL_MAXIMUM);
    expect(levelFor(10_000_000).nextXP).toBeUndefined();
  });

  it("levelsUnlockGarageItemsAndTheStandardLookIsFree", () => {
    const worn: GarageItem[] = [
      ...(["mint", "white", "white", "black", "navy", "white", "white"] as const).map((paint) => ({ kind: "paint" as const, paint })),
      { kind: "design", design: "sidePanels" },
      { kind: "sponsor", sponsor: "polderwind" },
      { kind: "lens", lens: "blue" },
      { kind: "rims", rims: "mid" },
    ];
    expect(worn.every((item) => isGarageUnlocked(item, 1))).toBe(true);
    expect(isGarageUnlocked({ kind: "tanWalls" }, 9)).toBe(false);
    expect(isGarageUnlocked({ kind: "tanWalls" }, 10)).toBe(true);
    expect(garageUnlocked(9, 11)).toEqual([{ kind: "tanWalls" }, { kind: "lens", lens: "gold" }]);
    expect(nextGarageUnlock(10)?.item).toEqual({ kind: "lens", lens: "gold" });
    expect(new Set(GARAGE_SCHEDULE.map((e) => e.level)).size).toBe(GARAGE_SCHEDULE.length);
  });

  it("theTestFTPFromACurveMatchesTheStream", () => {
    const power = Array.from({ length: 1500 }, (_, i) => (i < 1200 ? 300 : 150));
    expect(testFTP("ftp20", power)).toBe(testFTPFromCurve("ftp20", meanMax(power)));
    expect(testFTPFromCurve("ftp20", { "1200": 300 })).toBe(279);
  });
});

const world: World = {
  routes: [
    { id: "polder-ring", name: "Polder Ring", style: "flats", isLoop: true, lengthM: 10_000, gainM: 5, isClassicClimb: false, profile: [], grades: [], segments: [] },
    { id: "ventoux-bedoin", name: "Mont Ventoux", style: "classic", isLoop: false, lengthM: 40_000, gainM: 1600, isClassicClimb: true, profile: [], grades: [], segments: [] },
  ],
  climbs: [{ segmentID: "ventoux-bedoin", name: "Mont Ventoux" }],
  segmentIDs: ["ventoux-bedoin", "harbour-sprint"],
};

function week(offset: number, sessions: PlannedSession[], cycle = 1, weekInCycle = 1): TrainingWeek {
  return { start: cal.addDays(monday, 7 * offset), phase: "base", cycle, weekInCycle, targetTSS: 300, sessions };
}

const compute = (activities: Activity[], weeks: TrainingWeek[], now: string) =>
  computeProgression(ctx, activities, { id: "plan", anchor: monday, weeks, updatedAt: monday }, now, world);
const achievement = (id: string, p: ReturnType<typeof compute>): Achievement | undefined => p.achievements.find((a) => a.id === id);
const count = (id: string, p: ReturnType<typeof compute>) => achievement(id, p)?.earned.length;

describe("ProgressionTests, recomputed", () => {
  it("progressionIsTheSameRecomputed", () => {
    const activities = fixture("activities-spring");
    const now = "2026-04-02T07:00:00Z";
    const first = compute(activities, [], now);
    expect(compute([...activities].reverse(), [], now)).toEqual(first);
    expect(first.level.number).toBeGreaterThan(1);
  });
});

describe("AchievementTests", () => {
  it("aRestDayRestedKeepsTheStreakAndAHardRideBreaksIt", () => {
    const rides = [ride("t", day(1), 60, 50), ride("th", day(3), 60, 50)];
    const sessions = [session("rec-60", 1, 50, "t"), session("rec-60", 3, 50, "th")];
    expect(compute(rides, [week(0, sessions)], day(7, 9)).streak).toBe(7);
    expect(compute([...rides, ride("spin", day(5), 40, 20)], [week(0, sessions)], day(7, 9)).streak).toBe(7);
    expect(compute([...rides, ride("hard", day(5), 120, 140)], [week(0, sessions)], day(7, 9)).streak).toBe(1);
  });

  it("aMissedSessionBreaksTheStreakAndRidingEveryDayDoesNotBuildOne", () => {
    const missed = { ...session("rec-60", 2, 50), status: "missed" as const };
    expect(compute([], [week(0, [missed])], day(7, 9)).streak).toBe(4);
    const daily = Array.from({ length: 7 }, (_, k) => ride(`d${k}`, day(k), 120, 140));
    expect(compute(daily, [week(0, [])], day(7, 9)).bestStreak).toBe(0);
  });

  it("aStreakMilestoneIsEarnedOnTheDayItsReached", () => {
    const streak = achievement("streak", compute([], [week(0, []), week(1, [])], day(14, 9)));
    expect(cal.isSameDay(streak!.earned[0]!, day(6))).toBe(true);
    expect(streak!.earned.length).toBe(2);
    expect(streak!.title).toBe("14 days on plan");
    expect(streak!.progressLabel).toBe("Best 14, next tier 30");
  });

  it("aPerfectWeekNeedsEverySessionDoneAndNoneOverdone", () => {
    const done = [session("rec-60", 1, 50, "a")];
    const easy = ride("a", day(1), 60, 52);
    expect(count("perfect-week", compute([easy], [week(0, done)], day(8)))).toBe(1);
    expect(count("perfect-week", compute([easy], [week(0, done)], day(5)))).toBe(0);
    expect(count("perfect-week", compute([ride("a", day(1), 60, 95)], [week(0, done)], day(8)))).toBe(0);
    expect(count("perfect-week", compute([easy], [week(0, [...done, session("rec-60", 4, 50)])], day(8)))).toBe(0);
  });

  it("aBlockCountsOnceItsOverWithEightyPercentDone", () => {
    const rides: Activity[] = [];
    const weeks = [0, 1, 2, 3].map((index) =>
      week(
        index,
        [0, 1, 2, 3, 4].map((n) => {
          const id = `w${index}s${n}`;
          const doneIt = !(index === 3 && n >= 1);
          if (doneIt) rides.push(ride(id, day(index * 7 + n), 60, 50));
          return session("rec-60", index * 7 + n, 50, doneIt ? id : undefined);
        }),
        1,
        index + 1,
      ),
    );
    expect(count("block-complete", compute(rides, weeks, day(28, 9)))).toBe(1);
    expect(count("block-complete", compute(rides, weeks, day(26)))).toBe(0);
    expect(count("block-complete", compute(rides.slice(0, -1), [...weeks.slice(0, -1), week(3, [], 1, 4)], day(28, 9)))).toBe(1);
  });

  const ftp20 = () => ctx.lib.templates("test").find((t) => t.test === "ftp20")!;

  it("aTestAboveTheEstimateRaisesFTP", () => {
    const before = { ...ride("before", day(0), 60, 60), meanMax: { "180": 320, "300": 300, "600": 280, "1200": 260 } };
    const test = { ...ride("test", day(2), 60, 70), meanMax: { "1200": 300 } };
    const planned = session(ftp20().id, 2, 70, "test");
    expect(count("ftp-up", compute([before, test], [week(0, [planned])], day(3)))).toBe(1);
    expect(count("ftp-up", compute([before, { ...test, meanMax: { "1200": 250 } }], [week(0, [planned])], day(3)))).toBe(0);
  });

  it("aTestRiddenFromTheLibraryRaisesFTPToo", () => {
    const before = { ...ride("before", day(0), 60, 60), meanMax: { "180": 320, "300": 300, "600": 280, "1200": 260 } };
    const test = { ...ride("test", day(2), 60, 70), meanMax: { "1200": 300 } };
    expect(count("ftp-up", compute([before, test], [], day(3)))).toBe(0);
    expect(count("ftp-up", compute([before, { ...test, workoutID: ftp20().id }], [], day(3)))).toBe(1);
    expect(count("ftp-up", compute([before, { ...test, workoutID: "vo2-5x4" }], [], day(3)))).toBe(0);
  });

  it("theFirstVO2SessionAtNinetyFivePercentEarnsItsBadge", () => {
    const vo2 = session("vo2-5x4", 1, 80, "a", true);
    expect(count("vo2-nailed", compute([ride("a", day(1), 60, 80, 0.96)], [week(0, [vo2])], day(2)))).toBe(1);
    expect(count("vo2-nailed", compute([ride("a", day(1), 60, 80, 0.9)], [week(0, [vo2])], day(2)))).toBe(0);
  });

  it("recoveryRidesCountTowardEasyMeansEasyOnlyWhenEasy", () => {
    const rides = [0, 1, 2, 3, 4].map((k) => ride(`r${k}`, day(k), 45, k === 4 ? 60 : 30));
    const sessions = [0, 1, 2, 3, 4].map((k) => session("rec-45", k, 30, `r${k}`));
    const p = compute(rides, [week(0, sessions)], day(6));
    expect(achievement("easy-means-easy", p)?.progressLabel).toBe("4 of 5");
    expect(count("easy-means-easy", p)).toBe(0);
  });

  it("everestCountsEveryRidesClimbing", () => {
    const rides = Array.from({ length: 10 }, (_, k) => ({ ...ride(`c${k}`, day(k), 120, 100), elevationM: 1000 }));
    const everest = achievement("everest", compute(rides, [], day(11)));
    expect(everest?.earned.length).toBe(1);
    expect(cal.isSameDay(everest!.earned[0]!, day(8))).toBe(true);
    expect(everest?.progressLabel).toBe("1,152 of 8,848 m");
  });

  it("aRouteBadgeNeedsAFullLapOfItsRoute", () => {
    const short = { ...ride("a", day(0), 20, 15), routeID: "polder-ring", distanceM: 6000 };
    const lap = { ...ride("b", day(1), 25, 20), routeID: "polder-ring", distanceM: 10_050 };
    expect(progressionBadge(compute([short], [], day(2)), "polder-ring")?.completions.length).toBe(0);
    const p = compute([short, lap], [], day(2));
    expect(progressionBadge(p, "polder-ring")?.completions.length).toBe(1);
    expect(count("all-of-aeolia", p)).toBe(1);
  });

  it("summitsAndSegmentsComeFromSegmentEfforts", () => {
    const effort = { segmentID: "ventoux-bedoin", name: "Mont Ventoux", kind: "climb", lengthM: 21_000, seconds: 5400, startSec: 600 };
    const p = compute([{ ...ride("a", day(0), 120, 120), segmentEfforts: [effort] }], [], day(1));
    expect(count("summit-ventoux-bedoin", p)).toBe(1);
    expect(achievement("segment-hunter", p)?.progressLabel).toBe("1 of 2");
  });

  function event(id: string, offset: number, kind = "race", place?: number, categoryPlace?: number, jerseys?: string[]): Activity {
    const result: Record<string, unknown> = { eventID: id, kind, name: "Harbour Crit City", fieldSize: 25, categorySize: 18 };
    if (place !== undefined) result.place = place;
    if (categoryPlace !== undefined) Object.assign(result, { category: "C", categoryPlace });
    if (jerseys !== undefined) result.jerseys = jerseys;
    return { ...ride(id, day(offset), 40, 50), eventResult: result as Activity["eventResult"] };
  }

  it("racesFinishedPlacedAndInAJerseyEarnTheirEventBadges", () => {
    const rides = [event("dnf", 0), event("12th", 1, "race", 12), event("cat", 2, "race", 5, 2), event("win", 3, "race", 1, undefined, ["kom"]),
      event("group", 4, "groupRide")];
    const p = compute(rides, [], day(5));
    expect(achievement("first-race", p)?.earned.map((d) => cal.isSameDay(d, day(1)))).toEqual([true]);
    expect(count("podium", p)).toBe(2);
    expect(count("race-win", p)).toBe(1);
    expect(count("points-jersey", p)).toBe(1);
    expect(achievement("regular", p)?.progressLabel).toBe("5 of 10");
    const regular = Array.from({ length: 10 }, (_, k) => event(`e${k}`, k, "groupWorkout"));
    expect(achievement("regular", compute(regular, [], day(11)))?.earned.map((d) => cal.isSameDay(d, day(9)))).toEqual([true]);
  });

  it("aRideMomentShowsItsXPLevelUpUnlocksAndBadges", () => {
    const history = [0, 1].map((k) => ride(`h${k}`, day(k), 120, 90));
    history[0]!.elevationM = 0;
    const before = compute(history, [], day(3));
    const fresh = { ...ride("new", day(3), 60, 50), routeID: "polder-ring", distanceM: 10_000 };
    const moment = progressMoment(compute([...history, fresh], [], day(3, 20)), before, "new");
    expect(moment.xp).toBe(600);
    expect(leveledUp(moment) && moment.level.number === 3).toBe(true);
    expect(moment.unlocks.map((u) => u.title)).toEqual(["Yellow paint"]);
    expect(moment.routeBadges.map((b) => b.title)).toEqual(["Polder Ring"]);
    expect(moment.achievements.map((a) => a.title)).toContain("All of Aeolia");
    expect(garageItemTitle({ kind: "rims", rims: "deep" })).toBe("80 mm rims");
  });
});

describe("EventPlanTests", () => {
  it("anEventFinishedEarnsAQuarterMoreUnlessItOverrodeThePlan", () => {
    const key = session("vo2-5x4", 1, 80, undefined, true);
    const done = { ...key, status: "completed" as const };
    const race = (start: string, tss: number, sessionID?: string): Activity => ({
      ...ride("race", addSeconds(start, 18 * 3600), 60, tss),
      eventResult: { eventID: "e", kind: "race", name: "Harbour Crit City", place: 4, fieldSize: 30 },
      ...(sessionID ? { plannedSessionID: sessionID } : {}),
    });
    const fitting = race(key.date, key.plannedTSS, key.id);
    const free = race(addSeconds(key.date, 86_400), 90);
    const overdone = race(addSeconds(key.date, 2 * 86_400), key.plannedTSS * 3, key.id);
    const result = awards([fitting, free, overdone], (a) =>
      (a.id === "race" && a.startDate === fitting.startDate) || a.plannedSessionID !== undefined ? done : undefined,
    );
    expect(result[0]!.eventXP === 150 && awardTotal(result[0]!) === 600 + 300 + 150).toBe(true);
    expect(result[1]!.eventXP).toBe(150);
    expect(result[2]!.eventXP).toBe(0);
  });
});

describe("The answer's ride snapshot and Garage", () => {
  it("theRideSnapshotHoldsTheLevelsAheadTheMinutesLeftAndWhatsLeftToEarn", () => {
    const earlier = { ...ride("earlier", day(0), 99, 60), elevationM: 8000 };
    const lap = { ...ride("lap", day(1, 9), 60, 50), routeID: "polder-ring", distanceM: 10_000 };
    const now = day(1, 12);
    const p = compute([earlier, lap], [], now);
    const snapshot = rideProgressSnapshot(ctx, p, [earlier, lap], now, world);
    expect(snapshot.day).toBe(cal.day(now));
    expect(snapshot.xp).toBe(1590);
    expect(snapshot.xpPerMinute).toBe(10);
    expect(snapshot.minutesLeftToday).toBe(240);
    expect(snapshot.levels[0]).toEqual({ number: 3, xp: 2500, unlock: { title: "Yellow paint", symbol: "paintpalette.fill" } });
    expect(snapshot.levels.at(-1)?.number).toBe(LEVEL_MAXIMUM);
    expect(snapshot.levels.find((l) => l.number === 15)?.unlock).toBeUndefined();
    expect(snapshot.routes).toEqual([
      { id: "polder-ring", name: "Polder Ring", badgeM: 9900, earned: true },
      { id: "ventoux-bedoin", name: "Mont Ventoux", badgeM: 39_600, earned: false },
    ]);
    expect(snapshot.climbs).toEqual([{ segmentID: "ventoux-bedoin", name: "Mont Ventoux", earned: false }]);
    expect(snapshot.everest.count).toBe(0);
    expect(snapshot.everest.nextInM).toBeCloseTo(848, 6);
    // A day already past the cap earns nothing more.
    const long = ride("long", day(1, 13), 400, 200);
    expect(rideProgressSnapshot(ctx, p, [earlier, lap, long], day(1, 20), world).minutesLeftToday).toBe(0);
  });

  it("theGarageAnswerListsWhatsLockedAndWhatsNext", () => {
    const garage = garageProgress(10);
    expect(garage.unlocked).toBe(9);
    expect(garage.total).toBe(GARAGE_SCHEDULE.length);
    expect(garage.locked[0]).toEqual({ key: "lens.gold", level: 11 });
    expect(garage.locked.map((l) => l.key)).not.toContain("tanWalls");
    expect(garage.next).toEqual({ level: 11, title: "Gold mirror lenses", symbol: "eyeglasses" });
    expect(garageProgress(LEVEL_MAXIMUM).next).toBeUndefined();
    expect(garageProgress(LEVEL_MAXIMUM).locked).toEqual([]);
    const answer = progressionAnswer(ctx, compute([], [], day(0)), [], day(0), world);
    expect(answer.garage.locked).toHaveLength(GARAGE_SCHEDULE.length);
    expect(answer.ride.levels[0]?.number).toBe(2);
  });
});
