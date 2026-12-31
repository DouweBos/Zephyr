// Workout files' and custom workouts' rules (spec/engine/workout-import.md, custom-workouts.md), ported from
// WorkoutImportTests, WorkoutSetsAndRampsTests, CustomWorkoutTests and DeliveryLedgerTests. Assertions on the workout
// player (ride-time, stays Swift) are left out.
import { readFileSync } from "node:fs";
import { inflateRawSync } from "node:zlib";
import { describe, expect, it } from "vitest";
import { SERVED_CATALOG_FIXTURE } from "./support/servedCatalogFixture";
import {
  intensityFactor,
  RPE_BY_ZONE,
  servedCatalog,
  servedWorkout,
  stepsFor,
  blockFromStep,
  blockNotation,
  blockPeakPower,
  blocksFromNotation,
  blocksNotation,
  blockTotalSec,
  bundledLibrary,
  changedWorkouts,
  customTemplate,
  type CustomWorkout,
  durationMinutes,
  durationSec,
  emptyLedger,
  findShortReps,
  importContext,
  importedCustomWorkout,
  importSteps,
  importWorkout,
  isCustomId,
  isRamp,
  isWarmupOrCooldown,
  kindTitle,
  Library,
  makeBlock,
  newBlock,
  NotationError,
  parseNotation,
  type PlannedSession,
  type PlannedWorkout,
  plannedWorkout,
  recordDelivery,
  releasesTrainer,
  tss,
  workSec,
  type WorkoutImport,
  WorkoutImportError,
  type WorkoutImportContext,
  type WorkoutTemplate,
  zwoXML,
} from "../src/index";
import { TrainingCalendar } from "../src/core/calendar";
import { counterIds, type EngineContext } from "../src/core/context";
import { fixtureBytes } from "./support/fixtures";

const lib = bundledLibrary();
const ctx: EngineContext = { lib, cal: new TrainingCalendar("Europe/Amsterdam"), now: "2026-12-29T12:00:00Z", newId: counterIds() };
const context = importContext(250, 190, 170);
const utf8 = (text: string) => new Uint8Array(Buffer.from(text, "utf8"));

function read(name: string, c: WorkoutImportContext = context): WorkoutImport {
  return importWorkout(fixtureBytes(name), name, c);
}

function error(name: string, data?: Uint8Array): WorkoutImportError {
  try {
    importWorkout(data ?? fixtureBytes(name), name, context);
  } catch (e) {
    if (e instanceof WorkoutImportError) return e;
    throw e;
  }
  throw new Error(`${name} imported`);
}

const custom = (notation: string, name = "Mine"): WorkoutTemplate =>
  customTemplate({ id: "custom-test", name, notation, notes: "", updatedAt: ctx.now })!;
const workout = (notation: string, name = "Round trip"): CustomWorkout => ({
  id: "custom-rt",
  name,
  notation,
  notes: "",
  updatedAt: ctx.now,
});
const sum = (steps: { durationSec: number }[]) => steps.reduce((a, s) => a + s.durationSec, 0);

describe("workout import", () => {
  it("aZwiftWorkoutKeepsEveryBlock", () => {
    const imported = read("every-block.zwo");
    expect(imported.format === "zwo" && imported.name === "Every block & more").toBe(true);
    expect(imported.description).toBe("Over-unders, a ramp, free riding and a sprint.");
    expect(imported.notation).toBe(
      "wu10@25-75 5@88r90{Settle in, find your rhythm}{60s:One minute down} " +
        "5x(1@120r100{5s:Go}, 1@50r85{5s:Easy}) ramp4@60-90 3@95 2@70-80 10@~60 20s@!170 cd8@75-40",
    );
    expect(imported.notes).toEqual([
      "Block 1's cadence wasn't kept: ramps carry no cadence in Zephyr.",
      "Block 2 had 1 message timed past its end, not kept.",
      "Block 3's 1 message after the first interval wasn't kept; the first interval's show every rep.",
      "Block 9 (<Unknown>) isn't a block Zephyr knows, so it was skipped.",
      "Block 10 (<SteadyState>) has no duration, so it was skipped.",
    ]);
    const steps = importSteps(imported);
    expect(sum(steps)).toBe(600 + 300 + 600 + 240 + 180 + 120 + 600 + 20 + 480);
    expect(steps.some((s) => s.freeRide) && steps.some((s) => s.allOut && s.durationSec === 20)).toBe(true);
    const template = customTemplate(importedCustomWorkout(imported, "custom-x", ctx.now))!;
    expect(isCustomId(template.id) && template.name === "Every block & more").toBe(true);
  });

  it("spelledOutSetsFoldIntoRepeats", () => {
    expect(read("spelled-out.zwo").notation).toBe("3x(3@105, 2@50) 10@65");
    expect(read("sweet-spot.mrc").notation).toBe("5@50 5@60 3x(270s@90, 30s@120, 3@55) 5@45");
  });

  it("zwoWrittenByZephyrReadsBackTheSame", () => {
    const notation = "wu10@45-70 10@~60r85{Ride as you like} 3x(4@110{Go}, 3@50) cd8@65-40";
    const template = customTemplate(workout(notation))!;
    const imported = importWorkout(utf8(zwoXML(template, 250)), "Custom-Round-trip.zwo", context);
    const back = customTemplate(importedCustomWorkout(imported, "custom-back", ctx.now))!;
    expect(imported.name === "Round trip" && imported.notes.length === 0).toBe(true);
    expect(durationSec(back, "indoor")).toBe(durationSec(template, "indoor"));
    expect(Math.abs(tss(back, "indoor") - tss(template, "indoor"))).toBeLessThan(0.01);
    expect(imported.notation).toBe(notation);
  });

  it("ergAndMrcFilesTurnPointsIntoSteps", () => {
    const erg = read("ramp-and-fours.erg");
    expect(erg.format === "erg" && erg.name === "Ramp and fours" && erg.description === "Four by four with a ramp in").toBe(true);
    expect(erg.notation).toBe("wu10@40-70 4@110{First interval, settle in}{30s:Hold it} 3@50 3x(4@110, 3@50) 10@60 cd5@60-40");
    expect(erg.notes).toEqual(["1 message was timed after the workout ends, not kept."]);
    expect(read("ramp-and-fours.erg", importContext(300)).notation).toBe(erg.notation);
    const noFTP = read("seconds-no-ftp.erg", importContext(300));
    expect(noFTP.notation === "5@50 30s@100 270s@50" && noFTP.name === "seconds-no-ftp").toBe(true);
    expect(noFTP.notes).toEqual(["The file gives no FTP, so its watts were read against yours (300 W)."]);
    expect(read("seconds.mrc").notation).toBe("90s@55 45s@105");
  });

  it("fitWorkoutsMapEveryTarget", () => {
    const imported = read("intervals.fit");
    expect(imported.format === "fit" && imported.name === "FIT over-unders").toBe(true);
    expect(imported.description).toBe("Tempo, over-unders, then riding by feel and heart rate.");
    expect(imported.notation).toBe(
      "10@56-75 5@88-92r90{Tempo. Smooth} 4x(4@120-124{Over}, 3@~50) 5@~60r100 " +
        "10@~65{Heart rate zone 2} 5@~65{Heart rate 140–150 bpm} 4@76-90 5@40-60{Easy spin}",
    );
    expect(imported.notes).toEqual([
      "Step 6 runs until you press lap; it's 5 min here.",
      "Step 7 has a heart-rate target; it's a free ride at an expected 65%.",
      "Step 8 has a heart-rate target; it's a free ride at an expected 65%.",
      "Step 9 is 2.0 km, timed at 30 km/h: 4 min here.",
    ]);
    expect(read("intervals.fit", importContext(300)).notation).toContain("4x(4@100-103{Over}");
  });

  it("fitRepeatsNestAndBigEndianDefinitionsRead", () => {
    const imported = read("nested.fit");
    expect(imported.notation).toBe("5@50-60 2x(3x(30s@120, 30s@50), 2@60) 5x(1@90, 1@60) 5@~55");
    expect(imported.notes).toEqual([
      "Step 9 repeats for 10 min: 5 times here.",
      "Step 11 repeats steps that aren't there, so it was skipped.",
    ]);
    expect(imported.description === "" && imported.name === "Nested sets").toBe(true);
  });

  it("importedWorkoutsOpenInTheBuilderAndRideLikeBuiltOnes", () => {
    for (const name of ["every-block.zwo", "ramp-and-fours.erg", "sweet-spot.mrc", "intervals.fit", "nested.fit"]) {
      const saved = importedCustomWorkout(read(name), "custom-imported", ctx.now, "  Renamed  ", "Mine now");
      expect(saved.name === "Renamed" && saved.notes === "Mine now" && isCustomId(saved.id)).toBe(true);
      const template = customTemplate(saved)!;
      const blocks = blocksFromNotation(saved.notation);
      expect(blocks.reduce((a, b) => a + blockTotalSec(b), 0), name).toBe(durationSec(template, "indoor"));
      expect(tss(template, "indoor")).toBeGreaterThan(0);
    }
  });

  it("badFilesSayWhatsWrong", () => {
    const json = (e: WorkoutImportError) => e.toJSON();
    expect(json(error("route.gpx", utf8("<gpx/>")))).toMatchObject({ kind: "unsupported", fileName: "route.gpx" });
    expect(json(error("broken.zwo"))).toMatchObject({ kind: "unreadable", format: "zwo", reason: "its XML is broken at line 6" });
    expect(json(error("empty.zwo"))).toMatchObject({ kind: "noSteps", fileName: "empty.zwo" });
    expect(json(error("running.zwo"))).toMatchObject({ kind: "notCycling", sport: "running" });
    expect(json(error("running.fit"))).toMatchObject({ kind: "notCycling", sport: "running" });
    expect(json(error("backwards.erg"))).toMatchObject({ kind: "unreadable", format: "erg", reason: "its times go backwards at line 8" });
    expect(json(error("not-numbers.mrc"))).toMatchObject({ format: "mrc", reason: "line 6 isn't a time and a target" });
    expect(json(error("no-data.erg"))).toMatchObject({ format: "erg", reason: "it has no [COURSE DATA] section" });
    const fit = fixtureBytes("intervals.fit");
    const damaged = fit.slice();
    damaged[40]! ^= 0xff;
    expect(json(error("damaged.fit", damaged))).toMatchObject({ format: "fit", reason: "it's damaged (its checksum doesn't match)" });
    expect(json(error("short.fit", fit.slice(0, 200)))).toMatchObject({ format: "fit", reason: "it ends early" });
    // A recorded ride (FITEncoder's file) is refused in workouts.golden.test.ts's "recorded ride" case.
    expect(WorkoutImportError.noSteps("x.zwo").description).toBe("“x.zwo” has no steps to ride.");
  });

  it("filesAreKnownByContentWhenTheExtensionSaysNothing", () => {
    expect(importWorkout(fixtureBytes("spelled-out.zwo"), "download", context).format).toBe("zwo");
    expect(importWorkout(fixtureBytes("nested.fit"), "download.bin", context).format).toBe("fit");
  });
});

describe("sets and ramps", () => {
  it("aRepeatOfThreeOrMoreStepsOpensAsOneSetBlock", () => {
    const notation = "wu10@45-70 3x(2@95{Under}, 1@105r95{Over}, 2@95, 1@105, 4@50) cd8@65-40";
    const blocks = blocksFromNotation(notation);
    expect(blocks.map((b) => b.kind)).toEqual(["warmup", "set", "cooldown"]);
    const set = blocks[1]!;
    expect(set.repeats === 3 && set.steps.map((s) => s.durationSec).join() === "120,60,120,60,240").toBe(true);
    expect(set.steps.map((s) => s.power)).toEqual([0.95, 1.05, 0.95, 1.05, 0.5]);
    expect(set.steps[1]!.cadence).toBe(95);
    expect(set.steps.map((s) => s.cue)).toEqual(["Under", "Over", "", "", ""]);
    expect(blockTotalSec(set) === 3 * 600 && blockPeakPower(set) === 1.05).toBe(true);
    expect(blocksNotation(blocks)).toBe(notation);
    expect(blocksFromNotation("4x(4@105, 3@50)").map((b) => b.kind)).toEqual(["intervals"]);
    expect(blocksFromNotation("2x(3x(1@120, 1@50), 5@55)").length).toBe(14);
    expect(blocksFromNotation("3x(2@95, 1@105, 3@~50)").length).toBe(9);
    expect(blockNotation(newBlock("set"))).toBe("3x(2@95, 1@105, 2@95, 1@105, 4@50)");
    for (const entry of lib.catalog.workouts) {
      const rebuilt = parseNotation(blocksNotation(blocksFromNotation(entry.notation)));
      expect(sum(rebuilt), entry.id).toBe(sum(parseNotation(entry.notation)));
    }
  });

  it("shortRepsAreNamedByTheirWorkToRestPattern", () => {
    const thirties = custom("wu10 13x(30s@125, 30s@50) cd8");
    expect(thirties.category === "vo2max" && kindTitle(thirties) === "VO2max · 30/30").toBe(true);
    expect(kindTitle(custom("wu10 2x(13x(30s@118, 15s@50), 3@50) cd8"))).toBe("VO2max · 30/15");
    expect(kindTitle(custom("wu10 10x(40s@130, 20s@50) cd8"))).toBe("VO2max · 40/20");
    expect(custom("wu10 6x(30s@125, 30s@50) cd8").category).toBe("anaerobic");
    const longRests = custom("wu10 12x(30s@130, 90s@50) cd8");
    expect(longRests.category === "anaerobic" && kindTitle(longRests) === "Anaerobic").toBe(true);
    expect(custom("wu10 8x(20s@!170, 10s@50) cd8").category).toBe("sprint");
    expect(kindTitle(custom("wu10 5x(3@115, 3@50) cd8"))).toBe("VO2max");
    expect(workSec(findShortReps(parseNotation("13x(30s@125, 30s@50)"))[0]!)).toBe(390);
  });

  it("aRampMidWorkoutIsAGeneralRampCountedForTheCategory", () => {
    const steps = parseNotation("wu10 ramp20@90-110 cd5");
    expect(steps[1]!.kind === "ramp" && isRamp(steps[1]!) && !isWarmupOrCooldown(steps[1]!)).toBe(true);
    expect(steps[1]!.powerLow === 0.9 && steps[1]!.powerHigh === 1.1 && steps[1]!.durationSec === 1200).toBe(true);
    expect(() => parseNotation("ramp20")).toThrow(NotationError);
    expect(custom("wu10 ramp20@90-110 cd5").category).toBe("threshold");
    expect(custom("wu20@90-110 cd5").category).not.toBe("threshold");
    // The player's ramp (label, target second by second) stays Swift.
    const built = blockFromStep(steps[1]!);
    expect(built.kind === "ramp" && blockNotation(built) === "ramp20@90-110").toBe(true);
    const xml = zwoXML(custom("wu10@45-70 ramp10@80-110 5@50 cd8@65-40"), 250);
    expect(xml).toContain('<Ramp Duration="600" PowerLow="0.800" PowerHigh="1.100"/>');
    expect(importWorkout(utf8(xml), "Ramp.zwo", importContext(250)).notation).toBe("wu10@45-70 ramp10@80-110 5@50 cd8@65-40");
    const mrc = [
      "[COURSE HEADER]",
      "MINUTES PERCENT",
      "[END COURSE HEADER]",
      "[COURSE DATA]",
      "0 50",
      "10 75",
      "10 80",
      "20 120",
      "20 50",
      "25 50",
      "[END COURSE DATA]",
    ].join("\n");
    expect(importWorkout(utf8(mrc), "Ramp test.mrc", importContext(250)).notation).toBe("wu10@50-75 ramp10@80-120 5@50");
    const opening = importWorkout(utf8(mrc.replace("10 75\n10 80\n", "")), "Hard.mrc", importContext(250));
    expect(opening.notation.startsWith("ramp20@50-120")).toBe(true);
  });

  it("onlyStepsGivenAnOpenLengthMarkTheImportAdjusted", () => {
    const c = importContext(250);
    expect(read("intervals.fit", c).adjustedOpenSteps).toBe(true);
    expect(read("nested.fit", c).adjustedOpenSteps).toBe(false);
    expect(read("every-block.zwo", c).adjustedOpenSteps || read("ramp-and-fours.erg", c).adjustedOpenSteps).toBe(false);
  });
});

describe("custom workouts", () => {
  it("notationCarriesRampsFreeRidesAndCues", () => {
    const steps = parseNotation("wu12@40-75 10@~60r85{Ride as you like} 3x(4@110{Go, go (hard)}{30s:Hold it}, 3@50) cd6@70-45");
    expect(steps[0]!.kind === "warmup" && steps[0]!.powerLow === 0.4 && steps[0]!.powerHigh === 0.75 && steps[0]!.durationSec === 720).toBe(true);
    expect(steps[1]!.freeRide && releasesTrainer(steps[1]!) && steps[1]!.cadence === 85 && steps[1]!.kind === "steady").toBe(true);
    expect(steps[1]!.cues).toEqual([{ offsetSec: 0, text: "Ride as you like" }]);
    expect(steps[2]!.kind).toBe("interval");
    expect(steps[2]!.cues).toEqual([
      { offsetSec: 0, text: "Go, go (hard)" },
      { offsetSec: 30, text: "Hold it" },
    ]);
    expect(steps[3]!.kind === "recovery" && steps.length === 2 + 6 + 1).toBe(true);
    expect(steps[steps.length - 1]!.powerLow === 0.7 && steps[steps.length - 1]!.powerHigh === 0.45).toBe(true);
    expect(() => parseNotation("5@90{unclosed")).toThrow(NotationError);
  });

  it("blocksRoundTripThroughTheNotation", () => {
    const blocks = [
      newBlock("warmup"),
      newBlock("steady"),
      makeBlock({ kind: "intervals", durationSec: 30, power: 1.2, cadence: 100, repeats: 8, offDurationSec: 30, offPower: 0.5, cue: "Short and sharp" }),
      newBlock("freeRide"),
      makeBlock({ kind: "steady", durationSec: 15, power: 2.0, allOut: true }),
      newBlock("cooldown"),
    ];
    const notation = blocksNotation(blocks);
    expect(notation).toBe("wu10@45-70 10@65 8x(30s@120r100{Short and sharp}, 30s@50) 10@~60 15s@!200 cd8@65-40");
    const back = blocksFromNotation(notation);
    expect(blocksNotation(back)).toBe(notation);
    expect(back.map((b) => b.kind)).toEqual(["warmup", "steady", "intervals", "freeRide", "steady", "cooldown"]);
    expect(back.reduce((a, b) => a + blockTotalSec(b), 0)).toBe(sum(parseNotation(notation)));
  });

  it("aCatalogWorkoutOpensInTheBuilder", () => {
    for (const entry of lib.catalog.workouts.slice(0, 60)) {
      const rebuilt = parseNotation(blocksNotation(blocksFromNotation(entry.notation)));
      expect(sum(rebuilt), entry.id).toBe(sum(parseNotation(entry.notation)));
    }
  });

  it("aCustomWorkoutIsNamedByItsHardestMeaningfulWork", () => {
    expect(custom("wu10 5x(3@115, 3@50) cd8").category).toBe("vo2max");
    expect(custom("wu10 3x(10@98, 5@55) cd8").category).toBe("threshold");
    expect(custom("wu10 2x(20@90, 5@55) cd8").category).toBe("sweetSpot");
    expect(custom("wu10 8x(10s@!200, 5@55) cd8").category).toBe("sprint");
    expect(custom("wu10 4x(8@88r60, 4@55) cd8").category).toBe("torque");
    expect(custom("wu10 3x(8@95, 2@108, 4@55) cd8").category).toBe("threshold");
    expect(custom("wu10 3x(10@98, 5@55) 30s@!180 cd8").category).toBe("threshold");
    expect(custom("wu10 60@65 3@115 30@65 cd8").category).toBe("endurance");
    expect(custom("45@52").category).toBe("recovery");
    expect(custom("wu20@50-110 40@~95 cd10").category).toBe("endurance");
  });

  it("aCustomWorkoutRidesAsWrittenAndFollowsFTP", () => {
    const template = custom("wu10 60@65 cd8");
    expect(isCustomId(template.id)).toBe(true);
    expect(durationMinutes(template, "indoor"), "no indoor trim for the rider's own workout").toBe(78);
    const own = new Library(lib.catalog).register([template]);
    expect(own.template(template.id)).toEqual(template);
    expect(own.all.some((t) => t.id === template.id), "the planner never picks it").toBe(false);
    // Watts follow FTP: the player's are the apps'; the delivery's are the engine's.
    const at = (ftp: number) => plannedWorkout(ctx, session("s"), template, ftp).steps[1]!.targetWattsLow;
    expect(at(200) === 130 && at(300) === 195).toBe(true);
    own.unregister(template.id);
    expect(own.template(template.id)).toBeUndefined();
  });

  it("freeRidesReleaseTheTrainerAndShowCues", () => {
    const template = custom("5@~60{Spin easy} 5@90{Settle in}{60s:Halfway}");
    // The player's targets and cue timing stay Swift; the export and delivery are the engine's.
    const xml = zwoXML(template, 250);
    expect(xml.includes('<FreeRide Duration="300">') && xml.includes('<textevent timeoffset="60" message="Halfway"/>')).toBe(true);
    expect(xml).toContain("</SteadyState>");
    expect(plannedWorkout(ctx, session("s"), template, 250).steps[0]!.targetWattsHigh).toBe(0);
  });
});

function session(id: string, day = 0, templateID = lib.templates("endurance")[0]!.id): PlannedSession {
  return {
    id,
    date: ctx.cal.addDays("2026-12-28T11:00:00Z", day),
    kind: { ride: { templateID, variant: "indoor" } },
    plannedTSS: 60,
    durationMinutes: 60,
    status: "planned",
    isKey: false,
  };
}

describe("delivery ledger", () => {
  const template = lib.all.find((t) => durationMinutes(t, "indoor") >= 45)!;
  const planned = (id: string, day: number): PlannedWorkout => plannedWorkout(ctx, session(id, day, template.id), template, 250);

  it("aReplanSendsOnlyWhatItChanged", () => {
    let ledger = emptyLedger();
    const week = [planned("a", 0), planned("b", 2)];
    expect(changedWorkouts(ledger, week, "garmin")).toEqual(week);
    ledger = recordDelivery(ledger, week, week.map((w) => ({ id: w.id, status: "sent" as const })), week, "garmin");
    expect(changedWorkouts(ledger, week, "garmin")).toEqual([]);
    expect(changedWorkouts(ledger, week, "zwift")).toEqual(week);
    const moved = [week[0]!, planned("b", 3), planned("c", 4)];
    expect(changedWorkouts(ledger, moved, "garmin").map((w) => w.id)).toEqual(["b", "c"]);
  });

  it("failedSendsGoAgainAndDroppedRidesAreForgotten", () => {
    let ledger = emptyLedger();
    const week = [planned("a", 0), planned("b", 2)];
    ledger = recordDelivery(ledger, week, [{ id: "a", status: "sent" }, { id: "b", status: "failed" }], week, "garmin");
    expect(changedWorkouts(ledger, week, "garmin").map((w) => w.id)).toEqual(["b"]);
    ledger = recordDelivery(ledger, [], [], [week[1]!], "garmin");
    expect(changedWorkouts(ledger, week, "garmin").map((w) => w.id)).toEqual(["a", "b"]);
    expect(JSON.parse(JSON.stringify(ledger))).toEqual(ledger);
  });
});

describe("served workouts", () => {
  const lib = bundledLibrary();
  const t = lib.template("vo2-5x4")!;
  const served = servedWorkout(t);

  it("carries each variant's steps, length, load and zones as the engine scores them", () => {
    for (const v of ["indoor", "outdoor"] as const) {
      expect(served[v].durationSec).toBe(durationSec(t, v));
      expect(served[v].tss).toBeCloseTo(tss(t, v), 3);
      expect(served[v].intensityFactor).toBeCloseTo(intensityFactor(t, v), 3);
      expect(served[v].zoneSeconds.reduce((a, b) => a + b, 0)).toBe(durationSec(t, v));
      expect(served[v].steps).toHaveLength(stepsFor(t, v).length);
    }
  });

  it("folds repeats into blocks covering every step, and names the main efforts", () => {
    const covered = served.indoor.blocks.reduce((n, [repeats, count]) => n + repeats * count, 0);
    expect(covered).toBe(served.indoor.steps.length);
    expect(served.indoor.blocks.some(([repeats]) => repeats === 5)).toBe(true);
    const [repeats, index] = served.indoor.efforts[0]!;
    expect(repeats).toBe(5);
    expect(served.indoor.steps[index]!.zone).toBe(5);
  });

  it("flags the reps a rider may ride by feel, only on sessions that offer it", () => {
    expect(served.offersMaxSustainableEffort).toBe(true);
    expect(served.indoor.steps.filter((s) => s.byFeel)).toHaveLength(5);
    expect(servedWorkout(lib.template("ss-3x12")!).indoor.steps.some((s) => s.byFeel)).toBe(false);
  });

  it("serves every length of the library and its zone table", () => {
    const catalog = servedCatalog(lib);
    expect(catalog.workouts).toHaveLength(lib.all.length);
    expect(catalog.families).toHaveLength(lib.families.length);
    expect(catalog.zones.map((z) => z.rpe)).toEqual(RPE_BY_ZONE);
  });
});

describe("ZephyrKit's served catalog fixture", () => {
  it("is the catalog the backend serves (npx tsx engine/scripts/write-served-catalog.ts)", () => {
    // Rounded: Linux's and macOS's libm can differ in a number's last bits, which isn't a stale fixture.
    const rounded = (json: string) => JSON.parse(json, (_, v) => (typeof v === "number" ? Number(v.toPrecision(9)) : v));
    const stored = rounded(inflateRawSync(readFileSync(SERVED_CATALOG_FIXTURE)).toString("utf8"));
    expect(stored).toEqual(rounded(JSON.stringify(servedCatalog(bundledLibrary()))));
  });
});
