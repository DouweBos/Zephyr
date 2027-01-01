// The general strength library (spec/engine/workout-library.md, Strength library).
import { describe, expect, it } from "vitest";
import { bundledLibrary, servedCatalog, strengthMinutes, type MovementPattern, type StrengthFocus } from "../src/index";

const lib = bundledLibrary();
const PATTERNS: MovementPattern[] = [
  "squat", "hinge", "lunge", "stepUp", "horizontalPush", "verticalPush", "horizontalPull", "verticalPull", "carry",
  "antiExtension", "antiRotation", "antiLateralFlexion", "rotation", "hip", "calf", "upperBack", "grip", "plyometric",
  "mobility",
];
const FOCUSES: StrengthFocus[] = ["wholeBody", "lowerBody", "upperBody", "posteriorChain", "power", "core", "mobility"];
const LOWER: MovementPattern[] = ["squat", "hinge", "lunge", "stepUp", "plyometric"];

describe("strength library", () => {
  it("coversEveryMovementPatternWithThreeVariants", () => {
    const exercises = lib.catalog.exercises;
    expect(exercises.length).toBeGreaterThanOrEqual(35);
    expect(exercises.length).toBeLessThanOrEqual(45);
    for (const pattern of PATTERNS) expect(exercises.some((e) => e.pattern === pattern), pattern).toBe(true);
    for (const e of exercises) for (const kind of ["gym", "home", "none"] as const) expect(e.variants[kind], `${e.id} ${kind}`).toBeDefined();
    // Bodyweight is its own movement wherever that makes sense, not the gym lift renamed.
    const distinct = exercises.filter((e) => e.variants.gym!.name !== e.variants.none!.name).length;
    expect(distinct / exercises.length).toBeGreaterThan(0.6);
    expect(exercises.every((e) => !e.variants.none!.isLoaded || e.pattern === "carry")).toBe(true);
  });

  it("offersSessionsForEveryFocusWithAPrescription", () => {
    const sessions = lib.strengthSessions;
    expect(sessions.length).toBeGreaterThanOrEqual(20);
    expect(sessions.length).toBeLessThanOrEqual(25);
    for (const focus of FOCUSES) expect(sessions.some((s) => s.focus === focus), focus).toBe(true);
    const ids = new Set(lib.catalog.exercises.map((e) => e.id));
    for (const s of sessions) {
      expect(s.summary.length, s.id).toBeGreaterThan(0);
      for (const p of s.exercises) {
        expect(ids.has(p.exerciseID), `${s.id} ${p.exerciseID}`).toBe(true);
        expect(p.sets).toBeGreaterThan(0);
        expect(p.rpe).toBeGreaterThanOrEqual(3);
        expect(p.rpe).toBeLessThanOrEqual(8);
      }
    }
    expect(sessions.filter((s) => s.focus === "wholeBody" && s.phase === "foundation" && !s.novice && !s.equipment).length).toBeGreaterThanOrEqual(3);
    expect(sessions.some((s) => strengthMinutes(s) <= 20)).toBe(true);
  });

  it("loadsTheMainLowerBodyLiftHeavyOutsideTheNoviceSessions", () => {
    // The cycling trials' 4–10 RM, progressed heavier: 5 reps at RPE 8 (about 7 RM) with 3 minutes' rest.
    const loaded = lib.strengthSessions.filter((s) => s.phase === "foundation" && !s.novice && !s.equipment);
    for (const s of loaded.filter((s) => ["wholeBody", "lowerBody", "posteriorChain"].includes(s.focus))) {
      const main = s.exercises.find((p) => ["squat", "hinge"].includes(lib.exercise(p.exerciseID)!.pattern));
      expect(main, s.id).toBeDefined();
      expect(main!.reps, s.id).toBeLessThanOrEqual(6);
      expect(main!.rpe, s.id).toBeGreaterThanOrEqual(8);
      expect(main!.restSec, s.id).toBeGreaterThanOrEqual(180);
    }
  });

  it("keepsNoviceSessionsAtEightToTwelveRepsWithoutJumps", () => {
    const novice = lib.noviceSessions;
    expect(novice.length).toBe(2);
    for (const s of novice) {
      for (const p of s.exercises) {
        const pattern = lib.exercise(p.exerciseID)!.pattern;
        expect(pattern, `${s.id} ${p.exerciseID}`).not.toBe("plyometric");
        if (!p.isTimed) expect(p.reps >= 8 && p.reps <= 12, `${s.id} ${p.exerciseID}`).toBe(true);
        expect(p.rpe).toBeLessThanOrEqual(6);
      }
    }
    // Whole body: a lower-body lift, a push and a pull in each.
    for (const s of novice) {
      const patterns = s.exercises.map((p) => lib.exercise(p.exerciseID)!.pattern);
      expect(patterns.some((p) => LOWER.includes(p))).toBe(true);
      expect(patterns.some((p) => p === "horizontalPush" || p === "verticalPush")).toBe(true);
      expect(patterns.some((p) => p === "horizontalPull" || p === "verticalPull")).toBe(true);
    }
  });

  it("servesEachSessionsLengthAndLoad", () => {
    const served = servedCatalog(lib).strengthSessions;
    for (const s of served) {
      expect(s.durationMinutes).toBe(strengthMinutes(s));
      expect(s.tss).toBeGreaterThan(5);
      expect(s.tss).toBeLessThan(80);
    }
  });
});
