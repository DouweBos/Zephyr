// The workout library's rules (spec/engine/workout-library.md), ported from LibraryTests.swift and its neighbours.
import { describe, expect, it } from "vitest";
import {
  asRidden,
  bundledLibrary,
  catalog,
  derivesLengths,
  durationMinutes,
  durationSec,
  intensityFactor,
  isSprintHeavy,
  Library,
  makeTemplate,
  parseNotation,
  releasesTrainer,
  stepsFor,
  target,
  tss,
  withMaxSustainableEffort,
  type FitnessTest,
  type WorkoutTemplate,
} from "../src/index";

const lib = bundledLibrary();

describe("workout library", () => {
  it("catalogRoundTripsAndReplacesTheLibrary", () => {
    const round = JSON.parse(JSON.stringify(catalog));
    expect(round).toEqual(catalog);
    expect(derivesLengths(catalog.workouts[0]!)).toBe(false);
    const one = new Library({ version: "t", workouts: [catalog.workouts[0]!], exercises: [], strengthSessions: [] });
    expect(one.all.map((t) => t.id)).toEqual([catalog.workouts[0]!.id]);
    for (const w of catalog.workouts) expect(() => parseNotation(w.notation), w.id).not.toThrow();
    expect(catalog.strengthSessions.length).toBeGreaterThan(0);
    expect(catalog.exercises.length).toBeGreaterThanOrEqual(10);
  });

  it("notationParsesRepeatsRampsAndCadence", () => {
    const steps = parseNotation("wu10 3x(12@88-93, 5@55) 30s@150r100 cd8");
    expect(steps.length).toBe(9);
    expect(steps[0]!.kind).toBe("warmup");
    expect(steps[0]!.durationSec).toBe(600);
    expect(steps[1]).toMatchObject({ kind: "interval", powerLow: 0.88, powerHigh: 0.93 });
    expect(steps[2]!.kind).toBe("recovery");
    expect(steps[7]).toMatchObject({ durationSec: 30, cadence: 100 });
    expect(steps[8]!.kind).toBe("cooldown");
    expect(() => parseNotation("3x(12@88")).toThrow();
    expect(() => parseNotation("hello")).toThrow();
  });

  it("everySessionHasSaneIndoorAndOutdoorVariants", () => {
    for (const t of lib.all) {
      expect(durationMinutes(t, "outdoor"), t.id).toBeGreaterThanOrEqual(25);
      expect(durationMinutes(t, "indoor"), t.id).toBeLessThanOrEqual(durationMinutes(t, "outdoor"));
      expect(tss(t), t.id).toBeGreaterThan(10);
      expect(tss(t), t.id).toBeLessThan(400);
      expect(intensityFactor(t), t.id).toBeLessThan(1.1);
    }
  });

  it("hardWorkoutsComeInSeveralLengthsWithTheSameCore", () => {
    const lengths = lib.lengths("thr-2x20");
    expect(lengths.length).toBeGreaterThanOrEqual(5);
    expect(new Set(lengths.map((t) => t.family))).toEqual(new Set(["thr-2x20"]));
    const short = lengths[0]!;
    const long = lengths[lengths.length - 1]!;
    expect(short.id).toBe("thr-2x20");
    expect(durationMinutes(long)).toBeGreaterThanOrEqual(120);
    const intervals = (t: WorkoutTemplate) => t.steps.filter((s) => s.kind === "interval");
    expect(intervals(short)).toEqual(intervals(long));
    expect(lib.lengths("test-ftp20").length).toBe(1);
    expect(lib.lengths("end").length).toBe(12);
  });

  it("shortVO2EffortsAreRiddenHarder", () => {
    const two = lib.template("vo2-6x2")!.steps.find((s) => s.kind === "interval")!;
    const six = lib.template("vo2-3x6")!.steps.find((s) => s.kind === "interval")!;
    expect(target(two)).toBeGreaterThan(target(six) + 0.1);
  });

  it("sprintsReleaseTheTrainerAndRecoverFully", () => {
    for (const t of lib.all.filter((x) => x.category === "sprint")) {
      const steps = stepsFor(t, "indoor");
      steps.forEach((step, i) => {
        if (target(step) < 1.7) return;
        expect(step.allOut, t.id).toBe(true);
        if (step.durationSec >= 30 && i + 1 < steps.length) expect(steps[i + 1]!.durationSec, t.id).toBeGreaterThanOrEqual(480);
      });
    }
  });

  it("libraryCoversTorqueAndEveryTest", () => {
    expect(lib.families.filter((t) => t.category === "torque").length).toBeGreaterThanOrEqual(20);
    const tests: FitnessTest[] = ["ramp", "ftp20", "criticalPower", "anaerobic", "aerobicDurability", "anaerobicDurability", "warmup"];
    for (const test of tests) expect(lib.all.some((t) => t.test === test), test).toBe(true);
    expect(lib.all.filter((t) => t.isLongRide).length).toBeGreaterThanOrEqual(10);
  });

  it("indoorEnduranceIsShorterAndOutdoorGetsABand", () => {
    const long = lib.template("end-180")!;
    expect(durationMinutes(long, "indoor")).toBeLessThan(durationMinutes(long, "outdoor"));
    const steady = stepsFor(long, "outdoor").find((s) => s.kind === "steady")!;
    expect(steady.powerHigh - steady.powerLow).toBeGreaterThan(0.05);
    expect(stepsFor(long, "indoor").find((s) => s.kind === "steady")!.powerLow).toBe(0.68);
  });

  it("sprintHeavySessionsScoreWithAThirtySecondSmoothedIF", () => {
    const sprints = makeTemplate({ id: "s", name: "Sprints", category: "sprint", summary: "", steps: parseNotation("8x(10s@!180, 5@50)") });
    const steps = stepsFor(sprints, "indoor");
    const raw = Math.pow(steps.reduce((s, x) => s + Math.pow(target(x), 4) * x.durationSec, 0) / durationSec(sprints, "indoor"), 0.25);
    const smoothed = intensityFactor(sprints, "indoor");
    expect(smoothed).toBeLessThan(raw * 0.85);
    expect(smoothed).toBeGreaterThan(0.5);
    expect(isSprintHeavy(steps)).toBe(true);
    const steady = makeTemplate({ id: "t", name: "Threshold", category: "threshold", summary: "", steps: parseNotation("wu10 2x(10@100, 5@55) cd10") });
    expect(isSprintHeavy(stepsFor(steady, "indoor"))).toBe(false);
    expect(tss(lib.all.find((t) => t.category === "sprint")!, "indoor")).toBeGreaterThan(0);
  });

  it("chosenVO2RepsRideByFeelWithTheTrainerReleased", () => {
    const long = lib.template("vo2-5x4")!;
    const short = lib.template("vo2-3015-3x13")!;
    let profile: { maxSustainableFamilies?: string[] } = {};
    expect(asRidden(profile, long)).toBe(long);
    profile = withMaxSustainableEffort(withMaxSustainableEffort(profile, true, long.family), true, short.family);
    for (const t of [long, short]) {
      const ridden = asRidden(profile, t);
      const reps = ridden.steps.filter((s) => s.maxSustainable);
      expect(reps.length).toBeGreaterThan(0);
      expect(reps.every((s) => releasesTrainer(s) && target(s) >= 1.05)).toBe(true);
      expect(ridden.steps.filter((s) => !s.maxSustainable).every((s) => target(s) < 1.05 || s.kind === "warmup" || s.kind === "cooldown" || s.kind === "ramp")).toBe(true);
      expect(intensityFactor(ridden)).toBe(intensityFactor(t));
    }
    profile = withMaxSustainableEffort(profile, false, long.family);
    expect(asRidden(profile, long)).toBe(long);
    expect(profile.maxSustainableFamilies).toEqual([short.family]);
  });

  it("torqueIsAtSixtyRpmNearThresholdWithNoSeventyRpmTempo", () => {
    const steps = lib.all.filter((t) => t.category === "torque").flatMap((t) => stepsFor(t, "indoor"));
    const grinding = steps.filter((s) => (s.cadence ?? 999) <= 70 && !s.allOut);
    expect(grinding.length).toBeGreaterThan(0);
    expect(grinding.every((s) => s.cadence === 60 && s.powerLow >= 0.85)).toBe(true);
    expect(lib.all.some((t) => t.id.startsWith("torque-tempo-lowcad"))).toBe(false);
  });
});
