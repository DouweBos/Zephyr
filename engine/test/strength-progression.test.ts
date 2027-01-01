// Double progression from the last log (spec/engine/strength-load.md, Progression).
import { describe, expect, it } from "vitest";
import {
  bundledLibrary,
  lastSets,
  loadingOf,
  nextTarget,
  sizeAbove,
  steppedWeight,
  type Loading,
  strengthProgress,
  strengthVolumeKg,
  type Activity,
  type StrengthLog,
  type StrengthPrescription,
} from "../src/index";

const squat: StrengthPrescription = { exerciseID: "squat", sets: 3, reps: 6, isTimed: false, rpe: 7.5, restSec: 150 };
const plank: StrengthPrescription = { exerciseID: "plank", sets: 2, reps: 45, isTimed: true, rpe: 6, restSec: 45 };
const plates: Loading = { implement: "plates", lowerBody: true };
const platesUpper: Loading = { implement: "plates", lowerBody: false };
const dumbbells: Loading = { implement: "dumbbells", lowerBody: true };
const kettlebell: Loading = { implement: "kettlebell", lowerBody: true };
const last = (reps: number[], weightKg = 60, isTimed = false) => ({
  performedAt: "2026-12-20T17:00:00Z",
  templateID: "str-foundation-a",
  isTimed,
  sets: reps.map((r) => ({ reps: r, weightKg })),
});
const log = (performedAt: string, reps: number[], extra: Partial<StrengthLog> = {}): StrengthLog => ({
  id: performedAt,
  templateID: "str-foundation-a",
  performedAt,
  durationMinutes: 45,
  exercises: [{ exerciseID: "squat", sets: reps.map((r, i) => ({ id: `${i}`, reps: r, weightKg: 60, completed: true })) }],
  notes: "",
  updatedAt: performedAt,
  ...extra,
});

describe("strength progression", () => {
  it("addsARepUntilTheTopOfTheRangeThenWeight", () => {
    expect(nextTarget(squat, undefined, plates)).toEqual({ reps: 6, reason: "start" });
    expect(nextTarget(squat, last([6, 6, 6]), plates)).toEqual({ reps: 7, weightKg: 60, reason: "addRep" });
    expect(nextTarget(squat, last([8, 8, 8]), plates)).toEqual({ reps: 6, weightKg: 62.5, reason: "addWeight" });
    expect(nextTarget(squat, last([8, 8, 8], 24), dumbbells)).toEqual({ reps: 6, weightKg: 25, reason: "addWeight" });
  });

  it("stepsAShareOfTheLastWeightRoundedToTheEquipment", () => {
    // Lower body 5%, upper body 2.5%, to the nearest plate pair.
    expect(steppedWeight(100, plates)).toBe(105);
    expect(steppedWeight(140, plates)).toBe(147.5);
    expect(steppedWeight(100, platesUpper)).toBe(102.5);
    expect(steppedWeight(60, platesUpper)).toBe(62.5);
    // Dumbbells 2 kg to 20 kg, then 2.5 kg; kettlebells 4 kg; always at least the next size up.
    expect([sizeAbove(7, "dumbbells"), sizeAbove(18, "dumbbells"), sizeAbove(20, "dumbbells")]).toEqual([8, 20, 22.5]);
    expect(steppedWeight(24, dumbbells)).toBe(25);
    expect(steppedWeight(16, kettlebell)).toBe(20);
    expect(steppedWeight(0, plates)).toBe(2.5);
  });

  it("addsRepsFirstWhenTheEquipmentsJumpIsOverTenPercent", () => {
    // 16 → 18 kg dumbbells is 12.5%: the range widens to + 4 reps before the jump.
    expect(nextTarget(squat, last([8, 8, 8], 16), dumbbells)).toEqual({ reps: 9, weightKg: 16, reason: "addRep" });
    expect(nextTarget(squat, last([10, 10, 10], 16), dumbbells)).toEqual({ reps: 6, weightKg: 18, reason: "addWeight" });
    expect(nextTarget(squat, last([10, 10, 10], 16), kettlebell)).toEqual({ reps: 6, weightKg: 20, reason: "addWeight" });
    expect(nextTarget(squat, last([8, 8, 8], 20), platesUpper)).toEqual({ reps: 9, weightKg: 20, reason: "addRep" });
    // A loaded carry widens by seconds.
    const carry: StrengthPrescription = { exerciseID: "farmers-carry", sets: 3, reps: 40, isTimed: true, rpe: 7, restSec: 60 };
    expect(nextTarget(carry, last([55, 55, 55], 16, true), dumbbells)).toEqual({ reps: 60, weightKg: 16, reason: "addRep" });
    expect(nextTarget(carry, last([70, 70, 70], 16, true), dumbbells).weightKg).toBe(18);
    expect(nextTarget(carry, last([55, 55, 55], 30, true), dumbbells).weightKg).toBe(32.5);
  });

  it("readsTheLoadingFromTheExerciseAndEquipment", () => {
    const lib = bundledLibrary();
    expect(loadingOf(lib.exercise("squat"), "gym")).toEqual({ implement: "plates", lowerBody: true });
    expect(loadingOf(lib.exercise("bench-press"), "home")).toEqual({ implement: "dumbbells", lowerBody: false });
    expect(loadingOf(lib.exercise("kettlebell-swing"), "home")).toEqual({ implement: "kettlebell", lowerBody: true });
    expect(loadingOf(lib.exercise("pull-up"), "gym")).toBeUndefined();
    expect(loadingOf(lib.exercise("squat"), "none")).toBeUndefined();
  });

  it("repeatsWhenSetsWereMissedOrNearMaximal", () => {
    expect(nextTarget(squat, last([7, 6]), plates).reason).toBe("repeat");
    expect(nextTarget(squat, last([8, 8, 8]), plates, [8, 9, 10])).toEqual({ reps: 8, weightKg: 60, reason: "repeat" });
  });

  it("progressesBodyweightAndHoldsByRepsAndSeconds", () => {
    expect(nextTarget(squat, last([7, 7, 7], 0), undefined)).toEqual({ reps: 8, reason: "addRep", weightKg: undefined });
    expect(nextTarget(squat, last([10, 10, 10], 0), undefined).reason).toBe("harderVariant");
    expect(nextTarget(plank, last([45, 45], 0, true), undefined).reps).toBe(50);
    expect(nextTarget(plank, last([60, 60], 0, true), undefined).reason).toBe("harderVariant");
  });

  it("readsTheLatestLogWithTheSameEquipment", () => {
    const logs = [
      log("2026-12-10T17:00:00Z", [6, 6, 6]),
      log("2026-12-17T17:00:00Z", [8, 8, 8], { equipment: "home" }),
      log("2026-12-14T17:00:00Z", [7, 7, 7], { equipment: "gym" }),
    ];
    expect(lastSets(logs, "squat", "gym")?.sets.map((s) => s.reps)).toEqual([7, 7, 7]);
    expect(lastSets(logs, "squat", "home")?.sets.map((s) => s.reps)).toEqual([8, 8, 8]);
    const skipped = [log("2026-12-20T17:00:00Z", [6], { exercises: [{ exerciseID: "squat", skipped: true, sets: [] }] })];
    expect(lastSets(skipped, "squat", "gym")).toBeUndefined();
  });

  it("servesEverySessionsTargetsAndTheRecentSessions", () => {
    const lib = bundledLibrary();
    const activity = (l: StrengthLog): Activity => ({
      id: `strength-${l.id}`, source: "zephyr", name: "Whole Body A", sport: "strength", startDate: l.performedAt,
      durationSec: 2700, laps: [], strength: l, tss: 40,
    });
    const progress = strengthProgress(lib, [activity(log("2026-12-20T17:00:00Z", [8, 8, 8, 8]))], "gym", "2027-01-01T00:00:00Z");
    expect(Object.keys(progress.next).length).toBe(lib.strengthSessions.length);
    expect(progress.next["str-foundation-a"]!["squat"]).toEqual({ reps: 6, weightKg: 62.5, reason: "addWeight" });
    expect(progress.next["str-foundation-a"]!["bench-press"]!.reason).toBe("start");
    expect(progress.recent[0]).toMatchObject({ completedSets: 4, volumeKg: 1920, tss: 40 });
    expect(progress.last28Days).toBe(1);
    const carry = log("2026-12-21T17:00:00Z", [8]);
    carry.exercises.push({ exerciseID: "farmers-carry", isTimed: true, sets: [{ id: "c", reps: 40, weightKg: 24, completed: true }] });
    expect(strengthVolumeKg(carry)).toBe(480);
  });
});
