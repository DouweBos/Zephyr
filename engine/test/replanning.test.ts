// Replanning, plan edits, breaks and custom swaps (spec/engine/replanning.md, custom-workouts.md), ported from
// PlanEditsTests.swift, PlanBreakTests.swift, ReplanFromRidesTests.swift, EventPlanTests.swift and CustomWorkoutTests.swift.
import { describe, expect, it } from "vitest";
import {
  type Activity,
  activeBreak,
  applyCustomSwap,
  dropCustomSwaps,
  rescoreCustomSwaps,
  breakDays,
  catalog,
  customSwapPreview,
  customTemplate,
  durationSec,
  endBreak,
  isRideKind,
  Library,
  minutesOn,
  moveSession,
  ongoingBreak,
  OVERDONE_SHARE,
  PlanEditError,
  type PlanEditErrorKind,
  type PlannedSession,
  planWeek,
  rampIsEasy,
  rampLength,
  rampShare,
  replan,
  RETURN_RAMP_MAXIMUM_DAYS,
  returnRamp,
  revertSwap,
  type ReturnRamp,
  rideKind,
  scheduleWorkout,
  sessionName,
  sessionsOn,
  skipSession,
  startBreak,
  strengthKind,
  type TrainingPhase,
  type TrainingPlan,
  type TrainingWeek,
  tss,
  verdict,
  weekContains,
  weekDays,
  weekPlannedTSS,
  type WorkoutTemplate,
  zoneDeltaSeconds,
  tssDelta,
} from "../src/index";
import { activity, at, cal, ctx, ctxAt, day, firstKey, hours, keys, monday, sam } from "./support/planning";

const buildWeek = (profile = sam, start = monday) => planWeek(ctx, start, { cycle: 1, weekInCycle: 3, phase: "build" }, 500, profile);
const baseWeek = () => planWeek(ctx, monday, { cycle: 1, weekInCycle: 2, phase: "base" }, 450, sam);
const byId = (week: TrainingWeek, id: string) => week.sessions.find((s) => s.id === id);
const sameDay = (a: string, b: string) => cal.isSameDay(a, b);
const sameKind = (a: PlannedSession, b: PlannedSession) => JSON.stringify(a.kind) === JSON.stringify(b.kind);

function editError(edit: () => unknown): PlanEditErrorKind | undefined {
  try {
    edit();
  } catch (e) {
    if (e instanceof PlanEditError) return e.reason;
    throw e;
  }
  return undefined;
}

/** A ride carrying its planned session, at 18:00 on `on`. */
const zephyrRide = (session: PlannedSession, on: string, minutes: number, rideTSS: number, extra: Partial<Activity> = {}) =>
  activity("z", at(on, hours(18)), minutes * 60, {
    source: "zephyr",
    name: "Zephyr Ride",
    sport: "virtualRide",
    tss: rideTSS,
    plannedSessionID: session.id,
    ...extra,
  });

/** A quality session and the easy ride the day before it. */
function keyAfterEasy(week: TrainingWeek): [PlannedSession, PlannedSession] {
  for (const key of keys(week)) {
    const before = cal.addDays(key.date, -1);
    const easy = week.sessions.find((s) => isRideKind(s.kind) && !s.isKey && sameDay(s.date, before));
    if (easy) return [key, easy];
  }
  throw new Error("no easy ride before a quality session");
}

describe("plan edits", () => {
  it("skippingKeepsTheSessionButTakesItsLoadOutOfTheWeek", () => {
    const week = baseWeek();
    const session = week.sessions.find((s) => isRideKind(s.kind))!;
    const skipped = skipSession(ctx, session.id, week, "Away for work");
    expect(byId(skipped, session.id)?.status).toBe("skipped");
    expect(byId(skipped, session.id)?.note).toBe("Skipped: Away for work");
    expect(Math.abs(weekPlannedTSS(skipped) - (weekPlannedTSS(week) - session.plannedTSS))).toBeLessThan(0.01);
    expect(editError(() => skipSession(ctx, session.id, skipped, ""))).toBeDefined();
  });

  it("aMoveTradesPlacesAndRevertsLikeAWeatherMove", () => {
    const week = baseWeek();
    const easy = week.sessions.find((s) => !s.isKey && isRideKind(s.kind) && cal.weekday(s.date) !== 6)!;
    const target = weekDays(ctx, week).find(
      (d) =>
        !sameDay(d, easy.date) &&
        minutesOn(sam, cal.weekday(d)) >= easy.durationMinutes &&
        sessionsOn(ctx, week, d).some((s) => s.status === "planned"),
    )!;
    const moved = moveSession(ctx, easy.id, target, week, sam, monday, "Asked");
    expect(sameDay(byId(moved, easy.id)!.date, target)).toBe(true);
    for (const other of sessionsOn(ctx, week, target).filter((s) => s.status === "planned")) {
      expect(sameDay(byId(moved, other.id)!.date, easy.date)).toBe(true);
    }
    const sorted = (w: TrainingWeek) => [...w.sessions].sort((a, b) => (a.id < b.id ? -1 : 1));
    expect(sorted(revertSwap(ctx, easy.id, moved))).toEqual(sorted(week));
  });

  it("aHardSessionNeverMovesNextToAnotherOne", () => {
    const week = baseWeek();
    const ks = [...keys(week)].sort((a, b) => (a.date < b.date ? -1 : 1));
    expect(ks.length).toBeGreaterThanOrEqual(2);
    const next = cal.addDays(ks[1]!.date, 1);
    const besideSecond = weekContains(ctx, week, next) && !sameDay(next, ks[0]!.date) ? next : cal.addDays(ks[1]!.date, -1);
    expect(editError(() => moveSession(ctx, ks[0]!.id, besideSecond, week, sam, monday, ""))).toEqual({
      kind: "hardDaysBackToBack",
      neighbour: sessionName(ctx, ks[1]!),
    });
    expect(editError(() => moveSession(ctx, ks[0]!.id, day(9), week, sam, monday, ""))).toEqual({ kind: "notThisWeek" });
    expect(editError(() => moveSession(ctx, ks[0]!.id, day(0), week, sam, day(2), ""))).toEqual({ kind: "inThePast" });
  });

  it("schedulingSwapsTheDaysRideOrAddsOneWithThePlannersWarnings", () => {
    const week = baseWeek();
    const template = ctx.lib.templates("vo2max")[0]!;
    const rideDay = week.sessions.find((s) => isRideKind(s.kind) && s.status === "planned")!;
    const swapped = scheduleWorkout(ctx, template, rideDay.date, week, sam, monday);
    expect(swapped.sessionID).toBe(rideDay.id);
    expect(byId(swapped.week, rideDay.id)?.kind).toEqual(rideKind(template.id, "indoor"));
    expect(byId(swapped.week, rideDay.id)?.swap?.kind).toBe("custom");
    const empty = weekDays(ctx, week).find((d) => !sessionsOn(ctx, week, d).some((s) => isRideKind(s.kind)))!;
    const added = scheduleWorkout(ctx, template, empty, week, sam, monday);
    expect(added.week.sessions.length).toBe(week.sessions.length + 1);
    expect(byId(added.week, added.sessionID)?.note).toBe("Added by you");
  });
});

describe("plan breaks", () => {
  it("aSickCheckInPausesThePlanAsSkippedNotMissed", () => {
    const profile = startBreak(ctx, sam, "sick", at(day(2), hours(9)));
    const { week: paused, changes } = replan(ctx, buildWeek(), [], at(day(4), hours(9)), profile);
    for (const s of paused.sessions.filter((s) => s.date >= day(2))) {
      expect(s.status).toBe("skipped");
      expect(s.note).toBe("Paused while you're sick");
    }
    expect(paused.sessions.some((s) => s.status === "missed" && s.date >= day(2))).toBe(false);
    expect(paused.sessions.some((s) => s.status === "planned" && s.date >= day(2))).toBe(false);
    expect(changes.some((c) => c.message === "Your plan is paused while you're sick.")).toBe(true);
    expect(paused.sessions.filter((s) => s.date < day(2) && isRideKind(s.kind)).every((s) => s.status === "missed")).toBe(true);
  });

  it("breaksStartEndAndForgetTheirDays", () => {
    let profile = startBreak(ctx, sam, "injured", day(1));
    profile = startBreak(ctx, profile, "travelling", day(2));
    expect(profile.breaks?.length).toBe(1);
    expect(ongoingBreak(profile)?.reason).toBe("travelling");
    expect(breakDays(ctx, profile, day(3))).toEqual([1, 2, 3].map((d) => cal.day(day(d))));
    profile = endBreak(ctx, profile, day(5));
    expect(ongoingBreak(profile)).toBeUndefined();
    expect(breakDays(ctx, profile, day(10)).length).toBe(4);
    expect(activeBreak(ctx, profile, day(4))).toBeDefined();
    expect(activeBreak(ctx, profile, day(5))).toBeUndefined();
    profile = startBreak(ctx, profile, "sick", day(6));
    profile = endBreak(ctx, profile, at(day(6), 3600));
    expect(profile.breaks?.length).toBe(1);
    profile = startBreak(ctx, profile, "sick", day(60));
    expect(profile.breaks?.length).toBe(1);
    expect(ongoingBreak(profile)).toBeDefined();
  });

  it("theReturnRampStartsLowerAndGrowsWithTheTimeOff", () => {
    const short: ReturnRamp = { start: monday, daysOff: 4 };
    const long: ReturnRamp = { start: monday, daysOff: 20 };
    expect(rampShare(ctx, short, monday)!).toBeGreaterThan(rampShare(ctx, long, monday)!);
    expect(rampLength(short)).toBe(4);
    expect(rampLength(long)).toBe(20);
    expect(rampLength({ start: monday, daysOff: 40 })).toBe(RETURN_RAMP_MAXIMUM_DAYS);
    expect(rampShare(ctx, short, day(4))).toBeUndefined();
    expect(rampShare(ctx, long, day(10))!).toBeGreaterThan(rampShare(ctx, long, day(1))!);
    expect(rampIsEasy(ctx, long, day(9))).toBe(true);
    expect(rampIsEasy(ctx, long, day(10))).toBe(false);
    expect(returnRamp(ctx, { ...sam, breaks: [{ reason: "sick", start: day(-2), end: monday }] })).toBeUndefined();
    expect(returnRamp(ctx, { ...sam, breaks: [{ reason: "sick", start: day(-10), end: monday }] })?.daysOff).toBe(10);
  });

  it("theWeekBackIsLighterWithNoHardDayEarlyAndNoTest", () => {
    const profile = { ...sam, breaks: [{ reason: "sick" as const, start: day(-10), end: monday }] };
    const normal = buildWeek();
    const back = buildWeek(profile);
    expect(back.targetTSS).toBeLessThan(normal.targetTSS * 0.9);
    expect(keys(back).length).toBeLessThanOrEqual(1);
    const ramp = returnRamp(ctx, profile)!;
    expect(back.sessions.some((s) => s.isKey && rampIsEasy(ctx, ramp, s.date))).toBe(false);
    expect(back.sessions.filter((s) => rampShare(ctx, ramp, s.date) !== undefined).every((s) => s.note !== undefined)).toBe(true);
    const tested = planWeek(ctx, monday, { cycle: 3, weekInCycle: 1, phase: "base" }, 450, profile, { test: "ramp" });
    expect(tested.sessions.some((s) => s.note === "Fitness test")).toBe(false);
    expect(buildWeek(profile, day(21)).targetTSS).toBe(500);
  });

  it("aLongFreeRideAfterAPlannedSessionEasesTomorrowToo", () => {
    const week = buildWeek();
    const rides = week.sessions.filter((s) => isRideKind(s.kind) && !s.isKey).sort((a, b) => (a.date < b.date ? -1 : 1));
    const easy = rides.find((r) => week.sessions.some((s) => isRideKind(s.kind) && sameDay(s.date, at(r.date, 86_400))))!;
    const ride = activity("z", at(easy.date, hours(9)), (easy.durationMinutes + 120) * 60, {
      source: "zephyr",
      name: "Zephyr Ride",
      sport: "virtualRide",
      tss: easy.plannedTSS + 120,
      plannedSessionID: easy.id,
      sessionTSS: easy.plannedTSS,
    });
    const { week: replanned, changes } = replan(ctx, week, [ride], at(easy.date, hours(20)), sam);
    expect(byId(replanned, easy.id)?.status).toBe("completed");
    expect(changes.some((c) => c.message === "Tomorrow is easier after your long ride.")).toBe(true);
    const spin = { ...ride, durationSec: (easy.durationMinutes + 20) * 60, tss: easy.plannedTSS + 12 };
    const { changes: none } = replan(ctx, week, [spin], at(easy.date, hours(20)), sam);
    expect(none.some((c) => c.message.includes("long ride"))).toBe(false);
  });
});

describe("replanning from rides", () => {
  it("aRideCompletesTheSessionItWasRiddenForOnAnyDay", () => {
    const week = buildWeek();
    const rides = week.sessions.filter((s) => isRideKind(s.kind)).sort((a, b) => (a.date < b.date ? -1 : 1));
    const today = rides[0]!;
    const later = [...rides].reverse().find((s) => !sameDay(s.date, today.date))!;
    const ride = zephyrRide(later, today.date, later.durationMinutes, later.plannedTSS);
    const { week: replanned } = replan(ctx, week, [ride], at(today.date, hours(20)), sam);
    expect(byId(replanned, later.id)?.activityID).toBe("z");
    expect(byId(replanned, today.id)?.status).not.toBe("completed");
  });

  it("aPlannedRideRiddenMuchHarderEasesTomorrow", () => {
    const week = buildWeek();
    const [key, easy] = keyAfterEasy(week);
    const ride = zephyrRide(easy, easy.date, 90, Math.max(110, easy.plannedTSS * 2));
    const { week: replanned, changes } = replan(ctx, week, [ride], at(easy.date, hours(20)), sam);
    expect(byId(replanned, easy.id)?.status).toBe("completed");
    expect(byId(replanned, key.id)?.isKey).toBe(false);
    expect(changes.some((c) => c.message.includes("hard ride"))).toBe(true);
  });

  it("aRideAsPlannedChangesNothingElse", () => {
    const week = buildWeek();
    const key = firstKey(week);
    const ride = zephyrRide(key, key.date, key.durationMinutes, key.plannedTSS);
    const { week: replanned, changes } = replan(ctx, week, [ride], at(key.date, hours(20)), sam);
    expect(changes).toEqual([]);
    expect(replanned.sessions.length).toBe(week.sessions.length);
  });

  it("aQualitySessionCutShortIsRiddenAgainLaterOnce", () => {
    const week = buildWeek();
    const key = firstKey(week);
    const ride = zephyrRide(key, key.date, 15, key.plannedTSS * 0.25);
    const today = at(key.date, hours(20));
    const { week: replanned, changes } = replan(ctx, week, [ride], today, sam);
    expect(byId(replanned, key.id)?.status).toBe("completed");
    expect(replanned.sessions.filter((s) => sameKind(s, key) && s.status === "planned" && s.date > key.date).length).toBe(1);
    expect(changes.some((c) => c.message.includes("cut short"))).toBe(true);
    const { week: twice, changes: more } = replan(ctx, replanned, [ride], today, sam);
    expect(twice.sessions.length).toBe(replanned.sessions.length);
    expect(more.some((c) => c.message.includes("cut short"))).toBe(false);
  });

  it("aDeletedRideOpensItsSessionAgainWithoutASecondCopy", () => {
    const week = buildWeek();
    const key = firstKey(week);
    const ride = zephyrRide(key, key.date, 15, key.plannedTSS * 0.25);
    const { week: replanned } = replan(ctx, week, [ride], at(key.date, hours(20)), sam);
    const { week: after } = replan(ctx, replanned, [], cal.addDays(key.date, 1), sam);
    const session = byId(after, key.id)!;
    expect(session.status).toBe("missed");
    expect(session.activityID).toBeUndefined();
    expect(session.note).toBe("Rescheduled");
    expect(after.sessions.length).toBe(replanned.sessions.length);
    const asPlanned = zephyrRide(key, key.date, key.durationMinutes, key.plannedTSS);
    const { week: done } = replan(ctx, week, [asPlanned], at(key.date, hours(20)), sam);
    const { week: undone } = replan(ctx, done, [], at(key.date, hours(21)), sam);
    expect(byId(undone, key.id)?.status).toBe("planned");
    expect(byId(undone, key.id)?.activityID).toBeUndefined();
  });

  it("aWorkoutRiddenInsideALongerRideIsJudgedOnItsOwnPart", () => {
    const week = buildWeek();
    const key = firstKey(week);
    const today = at(key.date, hours(20));
    const cut = zephyrRide(key, key.date, key.durationMinutes, key.plannedTSS, { sessionTSS: key.plannedTSS * 0.25 });
    const { week: replanned, changes } = replan(ctx, week, [cut], today, sam);
    expect(byId(replanned, key.id)?.status).toBe("completed");
    expect(changes.some((c) => c.message.includes("cut short"))).toBe(true);
    const asPlanned = zephyrRide(key, key.date, 150, Math.max(110, key.plannedTSS * 2), { sessionTSS: key.plannedTSS });
    const { changes: none } = replan(ctx, week, [asPlanned], today, sam);
    expect(none.some((c) => c.message.includes("hard ride") || c.message.includes("cut short"))).toBe(false);
  });

  it("theVerdictOnARideMatchesWhatTheWeekDoes", () => {
    const week = buildWeek();
    const key = firstKey(week);
    const easy = week.sessions.find((s) => isRideKind(s.kind) && !s.isKey)!;
    expect(verdict(zephyrRide(key, key.date, key.durationMinutes, key.plannedTSS), key)).toBe("asPlanned");
    expect(verdict(zephyrRide(key, key.date, 20, key.plannedTSS * 0.3), key)).toBe("cutShort");
    expect(verdict(zephyrRide(easy, easy.date, 20, easy.plannedTSS * 0.3), easy)).toBe("asPlanned");
    expect(verdict(zephyrRide(easy, easy.date, 90, Math.max(110, easy.plannedTSS * 2)), easy)).toBe("overdone");
  });
});

describe("events in the plan", () => {
  const race = (minutes: number, on: string, raceTSS: number, session?: string): Activity =>
    activity("race", at(on, hours(18)), minutes * 60, {
      source: "zephyr",
      name: "Harbour Crit City",
      sport: "virtualRide",
      tss: raceTSS,
      ...(session ? { plannedSessionID: session } : {}),
      eventResult: { eventID: "e", kind: "race", name: "Harbour Crit City", place: 4, fieldSize: 30 },
    });

  it("aRaceStandingInCompletesTheSessionAndSaysSo", () => {
    const week = buildWeek();
    const key = firstKey(week);
    const { week: replanned, changes } = replan(ctx, week, [race(key.durationMinutes, key.date, key.plannedTSS, key.id)], at(key.date, hours(20)), sam);
    const done = byId(replanned, key.id)!;
    expect(done.status).toBe("completed");
    expect(done.activityID).toBe("race");
    expect(done.note).toBe("Ridden as Harbour Crit City");
    expect(changes).toEqual([]);
  });

  it("aRaceOnAnEasyDayIsOverdoneAndEasesTomorrow", () => {
    const week = buildWeek();
    const [key, easy] = keyAfterEasy(week);
    const ride = race(30, easy.date, 55);
    expect(verdict(ride, easy)).toBe("overdone");
    const { week: replanned, changes } = replan(ctx, week, [ride], at(easy.date, hours(20)), sam);
    expect(byId(replanned, key.id)?.isKey).toBe(false);
    expect(changes.some((c) => c.message.includes("hard ride"))).toBe(true);
    const { eventResult: _, ...plain } = ride;
    expect(verdict({ ...plain, tss: 20 }, easy)).toBe("asPlanned");
  });
});

describe("custom swaps", () => {
  let customs = 0;
  /** Registers a custom workout in its own library, as CustomWorkout and WorkoutLibrary.register do. */
  function custom(notation: string, name = "Mine") {
    const template = customTemplate({ id: `custom-test-${++customs}`, name, notation, notes: "", updatedAt: monday })!;
    const c = ctxAt(monday, new Library(catalog).register([template]));
    return { template, c };
  }
  const ride = (id: string, offset: number, key: boolean, rideTSS = 50, minutes = 60): PlannedSession => ({
    id,
    date: day(offset),
    kind: rideKind(ctx.lib.templates(key ? "threshold" : "endurance")[0]!.id, "indoor"),
    plannedTSS: rideTSS,
    durationMinutes: minutes,
    status: "planned",
    isKey: key,
  });
  const week = (sessions: PlannedSession[], phase: TrainingPhase = "build"): TrainingWeek => ({
    start: monday,
    phase,
    cycle: 1,
    weekInCycle: 2,
    targetTSS: 450,
    sessions,
  });
  const indoorTSS = (t: WorkoutTemplate) => tss(t, "indoor");

  it("aHarderSwapRiddenAsWrittenEasesTomorrow", () => {
    const { template: vo2, c } = custom("wu10 5x(3@115, 3@50) cd8");
    const swapped = applyCustomSwap(c, vo2, "easy", week([ride("easy", 1, false, 30), ride("next", 2, false)]), sam);
    const rideTSS = indoorTSS(vo2);
    const done = activity("z", at(day(1), hours(18)), durationSec(vo2, "indoor"), {
      source: "zephyr",
      name: "VO2",
      sport: "virtualRide",
      tss: rideTSS,
      plannedSessionID: "easy",
    });
    const session = byId(swapped, "easy")!;
    expect(rideTSS).toBeLessThan(session.plannedTSS * OVERDONE_SHARE);
    expect(verdict(done, session)).toBe("overdone");
    const { week: replanned } = replan(c, swapped, [done], at(day(1), hours(20)), sam);
    expect(byId(replanned, "next")?.note?.startsWith("Easier")).toBe(true);
  });

  it("aSwappedWorkoutCarriesItsLoadAndRevertsInOneTap", () => {
    const { template: vo2, c } = custom("wu10 5x(3@115, 3@50) cd8");
    const easy = ride("easy", 1, false, 40);
    const swapped = applyCustomSwap(c, vo2, "easy", week([easy]), sam);
    const session = swapped.sessions[0]!;
    expect(session.kind).toEqual(rideKind(vo2.id, "indoor"));
    expect(session.isKey).toBe(true);
    expect(session.plannedTSS).toBe(indoorTSS(vo2));
    expect(session.swap?.kind).toBe("custom");
    expect(session.swap?.originalTSS).toBe(40);
    expect(weekPlannedTSS(swapped)).toBe(indoorTSS(vo2));
    const reverted = revertSwap(c, "easy", swapped).sessions[0]!;
    expect(reverted.kind).toEqual(easy.kind);
    expect(reverted.plannedTSS).toBe(40);
    expect(reverted.isKey).toBe(false);
    expect(reverted.swap).toBeUndefined();
  });

  it("anEditedOrDeletedCustomWorkoutReachesItsSwaps", () => {
    const { template: vo2, c } = custom("wu10 5x(3@115, 3@50) cd8");
    const swapped = applyCustomSwap(c, vo2, "easy", week([ride("easy", 1, false, 40)]), sam);
    const plan = { weeks: [swapped] } as unknown as TrainingPlan;
    const longer = customTemplate({ id: vo2.id, name: "Mine", notation: "wu10 6x(4@115, 3@50) cd8", notes: "", updatedAt: monday })!;
    const rescored = rescoreCustomSwaps(plan, longer).weeks[0]!.sessions[0]!;
    expect(rescored.plannedTSS).toBe(indoorTSS(longer));
    expect(rescored.durationMinutes).toBeGreaterThan(swapped.sessions[0]!.durationMinutes);
    expect(rescored.swap?.originalTSS).toBe(40);
    const dropped = dropCustomSwaps(c, plan, vo2.id).weeks[0]!.sessions[0]!;
    expect(dropped.plannedTSS).toBe(40);
    expect(dropped.swap).toBeUndefined();
  });

  it("aSwapShowsTheLoadAndZoneDifference", () => {
    const planned = ride("e", 2, false, 45, 60);
    const { template, c } = custom("wu10 5x(3@115, 3@50) cd8", "VO2 fives");
    const preview = customSwapPreview(c, template, planned, week([planned]), sam);
    expect(preview.replacement.name).toBe("VO2 fives");
    expect(preview.replacement.isKey).toBe(true);
    expect(Math.abs(tssDelta(preview) - (indoorTSS(template) - 45))).toBeLessThan(0.001);
    expect(zoneDeltaSeconds(preview)[4]).toBe(900);
    expect(preview.replacement.zoneSeconds.reduce((a, b) => a + b, 0)).toBe(durationSec(template, "indoor"));
    expect(Math.abs(preview.weekTSSAfter - preview.weekTSSBefore - tssDelta(preview))).toBeLessThan(0.001);
  });

  it("aSwapWarnsWhenItBreaksTheWeeksIntent", () => {
    const { template: vo2, c } = custom("wu10 5x(3@115, 3@50) cd8");
    const easy = ride("easy", 1, false);
    const key = ride("key", 2, true, 80);
    const lift: PlannedSession = { id: "lift", date: day(0), kind: strengthKind("str-a"), plannedTSS: 25, durationMinutes: 45, status: "planned", isKey: false };
    const tomorrow = ride("tomorrow", 3, false);
    const preview = customSwapPreview(c, vo2, easy, week([lift, easy, key]), sam);
    expect(preview.warnings).toContainEqual({ kind: "hardDaysBackToBack", neighbour: sessionName(c, key), before: false });
    expect(preview.warnings).toContainEqual({ kind: "strengthDayBefore" });
    const long = custom("wu10 6x(3@115, 3@50) cd8");
    const recovery = customSwapPreview(long.c, long.template, easy, week([easy, tomorrow], "recovery"), sam);
    expect(recovery.warnings).toContainEqual({ kind: "recoveryWeek" });
    const light = ride("light", 2, false, 30);
    expect(customSwapPreview(c, vo2, light, week([light, tomorrow]), sam).warnings).toContainEqual({ kind: "tomorrowEases" });
    const spin = custom("45@60");
    expect(customSwapPreview(spin.c, spin.template, easy, week([easy]), sam).warnings).toEqual([]);
  });
});
