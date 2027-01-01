// Periodization and week planner rules (spec/engine/periodization.md, week-planner.md, replanning.md), ported from
// PlanningTests.swift, PlanningVarietyTests.swift and OnRampTests.swift.
import { describe, expect, it } from "vitest";
import {
  type AthleteProfile,
  cyclePosition,
  extendPlan,
  intensityFactor,
  isKeyCategory,
  isRideKind,
  isStrengthKind,
  keyCategories,
  keySessionCount,
  minutesOn,
  needsRecovery,
  phasesForCycle,
  planWeek,
  rampPoints,
  recentTemplates,
  replan,
  samplePlan,
  sessionsOn,
  SPRINT_FAMILY,
  SPRINT_RIDES_PER_WEEK,
  strengthCount,
  targetTSS,
  templateIdOf,
  testWeek,
  type TrainingFocus,
  type TrainingPhase,
  type TrainingPlan,
  type TrainingStatus,
  trainingStatus,
  type TrainingWeek,
  WEEKLY_FITNESS_RESPONSE,
  weekContaining,
  weekDays,
  type WorkoutCategory,
} from "../src/index";
import { activity, athlete, at, cal, ctx, day, dayIndex, firstKey, hours, keys, monday, sam, templateOf, templates } from "./support/planning";

const PHASES: TrainingPhase[] = ["base", "build", "recovery"];
const FOCUSES: TrainingFocus[] = ["gettingStarted", "comeback", "allRound", "climbing", "sprint", "endurance"];
const pos = (cycle: number, weekInCycle: number, phase: TrainingPhase) => ({ cycle, weekInCycle, phase });
const plan = (weekInCycle: number, phase: TrainingPhase, target: number, profile: AthleteProfile = sam) =>
  planWeek(ctx, monday, pos(1, weekInCycle, phase), target, profile);
const emptyPlan = (): TrainingPlan => ({ id: "plan", anchor: monday, weeks: [], updatedAt: ctx.now });

describe("periodization", () => {
  it("cyclesRollBaseBuildRecovery", () => {
    expect(phasesForCycle(1)).toEqual(["base", "base", "build", "recovery"]);
    expect(phasesForCycle(2)).toEqual(["base", "build", "build", "recovery"]);
    const position = cyclePosition(ctx, day(28), monday);
    expect(position).toMatchObject({ cycle: 2, weekInCycle: 1, phase: "base" });
  });

  it("aCompletedCycleRaisesFitnessAndRecoveryCutsLoad", () => {
    const profile = athlete({ weeklyHours: 14 });
    let fitness = 50;
    const loads: number[] = [];
    (["base", "base", "build", "recovery"] as TrainingPhase[]).forEach((phase, index) => {
      const load = targetTSS(pos(1, index + 1, phase), fitness, profile);
      loads.push(load);
      fitness += (load / 7 - fitness) * WEEKLY_FITNESS_RESPONSE;
    });
    expect(fitness).toBeGreaterThan(53);
    expect(loads[3]!).toBeLessThan(loads[2]! * 0.6);
    expect(loads[3]!).toBeGreaterThan(loads[2]! * 0.4);
    expect(targetTSS(pos(6, 3, "build"), 120, athlete({ weeklyHours: 5 }))).toBeLessThanOrEqual(5 * 60);
  });

  it("samplePlanIsOneCycleForATemplateRider", () => {
    for (const focus of FOCUSES) {
      const p = samplePlan(ctx, focus, 8, monday);
      expect(p.weeks.map((w) => w.phase)).toEqual(["base", "base", "build", "recovery"]);
      for (const week of p.weeks) {
        expect(week.sessions.some((s) => s.isKey)).toBe(true);
        expect(week.sessions.reduce((a, s) => a + s.durationMinutes, 0)).toBeLessThanOrEqual(8 * 60 + 30);
      }
      expect(p.weeks.flatMap((w) => w.sessions).some((s) => isStrengthKind(s.kind))).toBe(true);
      expect(samplePlan(ctx, focus, 12, monday).weeks[0]!.targetTSS).toBeGreaterThan(p.weeks[0]!.targetTSS);
    }
  });

  it("onRampsPlanFewerGentlerSessionsFromALowerLoad", () => {
    const start = samplePlan(ctx, "gettingStarted", 5, monday);
    const back = samplePlan(ctx, "comeback", 5, monday);
    const trained = samplePlan(ctx, "allRound", 5, monday);
    expect(start.weeks[0]!.targetTSS).toBeLessThan(back.weeks[0]!.targetTSS);
    expect(back.weeks[0]!.targetTSS).toBeLessThan(trained.weeks[0]!.targetTSS);
    const keyCounts = (p: TrainingPlan) => p.weeks.map((w) => keys(w).length);
    expect(keyCounts(start)).toEqual([1, 1, 1, 1]);
    expect(keyCounts(back)).toEqual([1, 1, 2, 1]);
    const hard: WorkoutCategory[] = ["threshold", "vo2max", "anaerobic", "sprint"];
    for (const p of [start, back]) {
      for (const week of p.weeks.filter((w) => w.phase === "base")) {
        expect(
          week.sessions.some((s) => s.isKey && isRideKind(s.kind) && hard.includes(templateOf(ctx, s)?.category ?? "endurance")),
        ).toBe(false);
      }
      expect(p.weeks.flatMap((w) => w.sessions).some((s) => templateIdOf(s.kind) === "str-power")).toBe(false);
    }
  });

  it("enduranceBuildIncludesVO2max", () => {
    expect(keyCategories("endurance", "build")).toContain("vo2max");
  });

  it("focusChangesTheQualitySessions", () => {
    const week = planWeek(ctx, monday, pos(2, 2, "build"), 500, { ...sam, focus: "sprint" });
    const categories = keys(week).map((s) => templateOf(ctx, s)?.category).filter((c) => c !== undefined);
    expect(categories.length).toBeGreaterThan(0);
    expect(categories.every((c) => ["anaerobic", "sprint", "vo2max"].includes(c!))).toBe(true);
  });

  it("baseCyclesRotateTorqueIn", () => {
    const categories = [1, 2, 3].flatMap((cycle) =>
      [1, 2].flatMap((weekInCycle) =>
        templates(ctx, planWeek(ctx, monday, pos(cycle, weekInCycle, "base"), 450, sam))
          .filter((t) => isKeyCategory(t.category))
          .map((t) => t.category),
      ),
    );
    expect(categories).toContain("torque");
  });

  it("getStartedMovesToTwoQualitySessionsAfterTwoCycles", () => {
    const profile = { ...sam, focus: "gettingStarted" as const };
    for (const cycle of [1, 2]) expect(keys(onRampWeek(profile, cycle, 1)).length).toBe(1);
    expect(keys(onRampWeek(profile, 3, 1)).length).toBe(2);
    expect(keys(onRampWeek(profile, 3, 3)).length).toBe(2);
    expect(keys(onRampWeek(profile, 3, 4)).length).toBe(1);
  });

  it("fatigueConstantAndThresholdHeartRateAreTheRiders", () => {
    // Periodization's line of the test; metrics-load.test.ts ports the rest.
    expect(rampPoints(20)).toBe(4);
    expect(rampPoints(100)).toBe(8);
  });

  it("theLongerTheComebackBreakTheLowerItStarts", () => {
    const first = pos(1, 1, "base");
    const target = (gap: AthleteProfile["comebackBreak"]) =>
      targetTSS(first, 0, athlete({ focus: "comeback", weeklyHours: 6, comebackBreak: gap }));
    expect(target("underAMonth")).toBeGreaterThan(target("oneToThreeMonths"));
    expect(target("oneToThreeMonths")).toBeGreaterThan(target("overThreeMonths"));
    expect(target("overThreeMonths")).toBe(targetTSS(first, 0, athlete({ focus: "gettingStarted", weeklyHours: 6 })));
    expect(target("underAMonth")).toBeLessThan(targetTSS(first, 0, athlete({ focus: "allRound", weeklyHours: 6 })));
  });
});

function onRampWeek(profile: AthleteProfile, cycle: number, weekInCycle: number, status: TrainingStatus = "trained"): TrainingWeek {
  const phase = phasesForCycle(cycle)[weekInCycle - 1]!;
  return planWeek(ctx, monday, pos(cycle, weekInCycle, phase), 400, profile, { status });
}

describe("week planner", () => {
  it("keepsOneStrengthSessionInBuildForRidersWhoChoseTwo", () => {
    const two = { ...sam, strengthPerWeek: 2 };
    expect(PHASES.map((phase) => strengthCount(phase, two))).toEqual([2, 1, 1]);
    const strength = (week: TrainingWeek) => week.sessions.filter((s) => isStrengthKind(s.kind)).length;
    expect(strength(plan(1, "base", 450, two))).toBe(2);
    expect(strength(plan(3, "build", 450, two))).toBe(1);
  });

  it("weekPlanKeepsHardDaysApartAndFitsAvailability", () => {
    for (const phase of PHASES) {
      const week = plan(phase === "recovery" ? 4 : phase === "build" ? 3 : 1, phase, 450);
      const keyDays = keys(week).map((s) => dayIndex(s.date)).sort((a, b) => a - b);
      expect(keyDays.length).toBe(keySessionCount(phase, sam.focus, 1, 6));
      for (let i = 1; i < keyDays.length; i++) expect(keyDays[i]! - keyDays[i - 1]!).toBeGreaterThan(1);
      for (const d of weekDays(ctx, week)) {
        const used = sessionsOn(ctx, week, d).reduce((a, s) => a + s.durationMinutes, 0);
        expect(used).toBeLessThanOrEqual(minutesOn(sam, cal.weekday(d)) + 5);
      }
      expect(week.sessions.filter((s) => isStrengthKind(s.kind)).length).toBe(strengthCount(phase, sam));
      expect(sessionsOn(ctx, week, monday)).toEqual([]);
      for (const s of week.sessions.filter((s) => isStrengthKind(s.kind))) {
        const d = dayIndex(s.date);
        expect(keyDays).not.toContain(d + 1);
        if (keyDays.includes(d)) expect(s.note).toBe("After your ride, at least 3 hours apart");
      }
      if (phase === "recovery") expect(keys(week).every((s) => s.durationMinutes <= 50)).toBe(true);
    }
  });

  it("rotationMemoryReadsTheWeeksBefore", () => {
    const p = extendPlan(ctx, undefined, sam, 55, monday);
    const recent = recentTemplates(ctx, p.weeks[2]!.start, p);
    const expected = [...new Set(p.weeks.slice(0, 2).flatMap((w) => w.sessions.map((s) => templateIdOf(s.kind))))].sort();
    expect(recent).toEqual(expected);
  });

  it("shortDaysFallBackToTheNextCategoryInTheRotation", () => {
    for (const focus of FOCUSES) {
      for (const week of samplePlan(ctx, focus, 5, monday).weeks) {
        expect(keys(week).length).toBe(keySessionCount(week.phase, focus, 1, 6));
      }
    }
  });

  it("shortDaysStillGetTheirQualitySession", () => {
    const rider = { ...sam, availability: { "1": 0, "2": 45, "3": 30, "4": 45, "5": 30, "6": 120, "7": 60 } };
    const week = planWeek(ctx, monday, pos(2, 2, "build"), 300, rider);
    expect(keys(week).length).toBe(2);
    expect(keys(week).every((s) => s.durationMinutes <= 45)).toBe(true);
  });

  it("recoveryLongRideIsSteadyAndLateBuildLongRideCarriesEfforts", () => {
    const easy = plan(4, "recovery", 280).sessions.find((s) => s.note === "Long ride")!;
    expect(easy).toBeDefined();
    const t = templateOf(ctx, easy);
    expect(t ? intensityFactor(t) : 1).toBeLessThanOrEqual(0.7);
    const long = plan(3, "build", 500).sessions.find((s) => s.note === "Long ride")!;
    expect(templateOf(ctx, long)?.isLongRide).toBe(true);
    expect(long.isKey).toBe(false);
  });

  it("testsAreScheduledAndCanBeTurnedOff", () => {
    const start = day(56);
    const p = extendPlan(ctx, emptyPlan(), sam, 55, start);
    expect(templates(ctx, weekContaining(ctx, p, start)!).some((t) => t.test === "ramp")).toBe(true);
    const fresh = extendPlan(ctx, undefined, { ...sam, hasSmartTrainer: false }, 0, monday);
    expect(templates(ctx, fresh.weeks[0]!).some((t) => t.test === "ftp20")).toBe(true);
    const none = extendPlan(ctx, emptyPlan(), { ...sam, plansTests: false }, 55, start);
    expect(none.weeks.flatMap((w) => templates(ctx, w)).every((t) => t.test === undefined)).toBe(true);
  });

  it("durabilityTestTakesTheLongRideEveryFourthCycle", () => {
    const position = pos(4, 3, "build");
    const test = testWeek(ctx, position, 60, sam, emptyPlan(), day(98));
    expect(test).toBe("aerobicDurability");
    const week = planWeek(ctx, monday, position, 520, sam, { test });
    expect(week.sessions.some((s) => s.note === "Fitness test" && templateOf(ctx, s)?.test === "aerobicDurability")).toBe(true);
  });

  it("consecutiveWeeksDontRepeatAQualityWorkout", () => {
    const p = extendPlan(ctx, undefined, sam, 55, monday);
    const families = p.weeks.map(
      (w) => new Set(templates(ctx, w).filter((t) => isKeyCategory(t.category) && t.test === undefined).map((t) => t.family)),
    );
    for (let i = 1; i < families.length; i++) {
      expect([...families[i]!].filter((f) => families[i - 1]!.has(f))).toEqual([]);
    }
  });

  it("onRampsLiftNoviceSessionsInTheirFirstCycles", () => {
    const strength = (week: TrainingWeek) =>
      week.sessions.map((s) => ctx.lib.strengthSession(templateIdOf(s.kind))).filter((s) => s !== undefined);
    for (const focus of ["gettingStarted", "comeback"] as const) {
      const profile = { ...sam, focus };
      for (const cycle of [1, 2]) {
        for (const weekInCycle of [1, 2, 3]) {
          const sessions = strength(onRampWeek(profile, cycle, weekInCycle));
          expect(sessions.length).toBeGreaterThan(0);
          expect(sessions.every((s) => s!.novice)).toBe(true);
        }
      }
      const later = strength(onRampWeek(profile, 3, 1));
      expect(later.length).toBeGreaterThan(0);
      expect(later.every((s) => !s!.novice && s!.phase === "foundation")).toBe(true);
      expect(strength(onRampWeek(sam, 1, 1)).every((s) => !s!.novice)).toBe(true);
      const jumps = ["box-jump", "skater", "pogo"];
      for (const session of ctx.lib.noviceSessions) {
        for (const item of session.exercises.filter((e) => !e.isTimed)) {
          expect(item.reps).toBeGreaterThanOrEqual(8);
          expect(item.reps).toBeLessThanOrEqual(12);
          expect(jumps).not.toContain(item.exerciseID);
        }
      }
    }
  });

  it("lessTrainedRidersGetQualitySessionsFurtherApart", () => {
    const profile = { ...sam, availability: { "1": 0, "2": 60, "3": 60, "4": 60, "5": 60, "6": 60, "7": 180 } };
    const gap = (status: TrainingStatus) => {
      const days = keys(onRampWeek(profile, 1, 3, status)).map((s) => dayIndex(s.date)).sort((a, b) => a - b);
      return days.length === 2 ? days[1]! - days[0]! : 0;
    };
    expect(gap("trained")).toBe(2);
    expect(gap("lessTrained")).toBe(3);
    expect(trainingStatus(30, "allRound")).toBe("lessTrained");
    expect(trainingStatus(70, "comeback")).toBe("lessTrained");
    expect(trainingStatus(70, "allRound")).toBe("trained");
  });

  it("sprintFocusCarriesShortSprintsInItsLongAndEnduranceRides", () => {
    const profile = { ...sam, focus: "sprint" as const };
    const family = (s: TrainingWeek["sessions"][number]) => templateOf(ctx, s)?.family;
    for (const weekInCycle of [1, 2]) {
      const sessions = onRampWeek(profile, 1, weekInCycle).sessions;
      const sprinted = sessions.filter((s) => family(s) === SPRINT_FAMILY);
      expect(sprinted.length).toBeGreaterThanOrEqual(1);
      expect(sprinted.length).toBeLessThanOrEqual(SPRINT_RIDES_PER_WEEK);
      expect(sessions.some((s) => s.note === "Long ride" && family(s) === SPRINT_FAMILY)).toBe(true);
      expect(sprinted.every((s) => !s.isKey)).toBe(true);
    }
    const sprints = ctx.lib.template("end-sprints-120")!;
    expect(sprints.steps.filter((s) => s.durationSec === 30).length).toBe(9);
    expect(onRampWeek(profile, 1, 4).sessions.some((s) => family(s) === SPRINT_FAMILY)).toBe(false);
    expect(onRampWeek(sam, 1, 1).sessions.some((s) => family(s) === SPRINT_FAMILY)).toBe(false);
  });
});

describe("replanning", () => {
  it("pastWeeksAreKeptAsThePlanRollsOn", () => {
    const p = extendPlan(ctx, undefined, sam, 55, monday);
    const later = extendPlan(ctx, p, sam, 55, at(monday, 20 * 7 * 86_400));
    expect(later.weeks[0]).toEqual(p.weeks[0]);
  });

  it("missedKeySessionMovesLaterInTheWeek", () => {
    const week = plan(3, "build", 500);
    const key = firstKey(week);
    const { week: replanned, changes } = replan(ctx, week, [], cal.addDays(key.date, 1), sam);
    expect(replanned.sessions.find((s) => s.id === key.id)?.status).toBe("missed");
    expect(changes.some((c) => c.message.includes("missed"))).toBe(true);
    expect(
      replanned.sessions.some((s) => JSON.stringify(s.kind) === JSON.stringify(key.kind) && s.date > key.date && s.status === "planned"),
    ).toBe(true);
  });

  it("completedActivityMarksSessionDone", () => {
    const week = plan(1, "base", 450);
    const ride = week.sessions.find((s) => isRideKind(s.kind))!;
    const done = activity("x", at(ride.date, hours(18)), 3600, { tss: 60 });
    const { week: replanned } = replan(ctx, week, [done], at(ride.date, 86_400 * 2), sam);
    const session = replanned.sessions.find((s) => s.id === ride.id)!;
    expect(session.status).toBe("completed");
    expect(session.activityID).toBe("x");
  });

  it("bigExtraRideMakesTomorrowEasy", () => {
    const week = plan(3, "build", 500);
    const key = firstKey(week);
    const dayBefore = cal.addDays(key.date, -1);
    const extra = activity("extra", at(dayBefore, hours(8)), 7200, { name: "Group ride", tss: 120 });
    const { week: replanned, changes } = replan(ctx, week, [extra], at(dayBefore, hours(20)), sam);
    expect(replanned.sessions.find((s) => s.id === key.id)?.isKey).toBe(false);
    expect(changes.length).toBeGreaterThan(0);
  });

  it("onlyHardOrLongExtraRidesEaseTomorrow", () => {
    const r = (minutes: number, tss: number) => activity("x", monday, minutes * 60, { tss });
    expect(needsRecovery(r(75, 53))).toBe(false);
    expect(needsRecovery(r(30, 45))).toBe(true);
    expect(needsRecovery(r(210, 150))).toBe(true);
    expect(needsRecovery(r(10, 18))).toBe(false);
  });

  it("tiredTurnsTodaysKeyIntoRecovery", () => {
    const week = plan(3, "build", 500);
    const key = firstKey(week);
    const { week: replanned, changes } = replan(ctx, week, [], at(key.date, 3600), sam, { tired: true });
    const today = replanned.sessions.find((s) => s.id === key.id)!;
    expect(today.isKey).toBe(false);
    expect(templateOf(ctx, today)?.category).toBe("recovery");
    expect(changes.length).toBe(1);
  });
});
