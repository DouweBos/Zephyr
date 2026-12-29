// Parity with ZephyrKit's workout library (Golden/LibraryGoldenTests.swift).
import { describe, it } from "vitest";
import {
  atMaxSustainableEffort,
  averageRPE,
  BLOCK_KINDS,
  type BlockKind,
  blockNotation,
  blockPeakPower,
  blocksFromNotation,
  blocksNotation,
  blockTotalSec,
  bundledLibrary,
  closestStrength,
  durationMinutes,
  durationSec,
  estimatedTSS,
  intensityFactor,
  kindTitle,
  NotationError,
  newBlock,
  offersMaxSustainableEffort,
  parseNotation,
  peakTarget,
  type RideVariant,
  stepBeats,
  stepsFor,
  stepWatts,
  strengthLogLoad,
  strengthMinutes,
  templateBreakdown,
  tss,
  WORKOUT_CATEGORIES,
  type WorkoutBlock,
  type WorkoutTemplate,
} from "../src/index";
import { expectParity, loadGolden } from "./support/golden";

const lib = bundledLibrary();
const written = new Set(lib.catalog.workouts.map((w) => w.id));

const variantFacts = (t: WorkoutTemplate, v: RideVariant, full: boolean) => ({
  steps: full ? stepsFor(t, v) : undefined,
  durationSec: durationSec(t, v),
  durationMinutes: durationMinutes(t, v),
  intensityFactor: intensityFactor(t, v),
  tss: tss(t, v),
});

describe("library parity", () => {
  it("builds every template at every length and variant", () => {
    const file = loadGolden("library/templates");
    for (const c of file.cases) {
      if (c.name === "index") {
        const families = [...new Set(lib.all.map((t) => t.family))].sort();
        expectParity(
          {
            all: lib.all.map((t) => t.id),
            families: lib.families.map((t) => t.id),
            lengths: Object.fromEntries(families.map((f) => [f, lib.lengths(f).map((t) => t.id)])),
            byCategory: Object.fromEntries(WORKOUT_CATEGORIES.map((cat) => [cat, lib.templates(cat).map((t) => t.id)])),
          },
          c,
        );
        continue;
      }
      const t = lib.template(c.input.id)!;
      const full = written.has(t.id);
      expectParity(
        {
          id: t.id,
          family: t.family,
          template: full ? t : undefined,
          indoor: variantFacts(t, "indoor", full),
          outdoor: variantFacts(t, "outdoor", full),
          peakTarget: peakTarget(t),
          kindTitle: kindTitle(t),
          offersMaxSustainableEffort: offersMaxSustainableEffort(t),
          atMaxSustainableEffort: offersMaxSustainableEffort(t) ? atMaxSustainableEffort(t).steps : undefined,
        },
        c,
      );
    }
  });

  it("parses notation, garbage included, as Swift does", () => {
    for (const c of loadGolden("library/notation").cases) {
      let output: unknown;
      try {
        output = { steps: parseNotation(c.input.notation) };
      } catch (e) {
        if (!(e instanceof NotationError)) throw e;
        output = { error: e.kind };
      }
      expectParity(output, c);
    }
  });

  const blockFacts = (b: WorkoutBlock) => ({
    ...b,
    totalSec: blockTotalSec(b),
    peakPower: blockPeakPower(b),
    notation: blockNotation(b),
  });

  it("round-trips notation through builder blocks", () => {
    for (const c of loadGolden("library/blocks").cases) {
      if (c.name.startsWith("new-")) {
        expectParity(blockFacts(newBlock(c.input.kind as BlockKind)), c);
        continue;
      }
      let output: unknown;
      try {
        const blocks = blocksFromNotation(c.input.notation);
        const notation = blocksNotation(blocks);
        let reparsed: unknown = [];
        try {
          reparsed = parseNotation(notation);
        } catch {
          reparsed = [];
        }
        output = { blocks: blocks.map(blockFacts), notation, reparsed };
      } catch {
        output = { error: true };
      }
      expectParity(output, c);
    }
    expectParity(BLOCK_KINDS.length, { name: "kinds", input: {}, output: 7 });
  });

  it("breaks every family down with watts and beats", () => {
    for (const c of loadGolden("library/breakdowns").cases) {
      const blocks = templateBreakdown(lib.template(c.input.id)!, c.input.variant);
      expectParity(
        blocks.map((b) => ({
          repeats: b.repeats,
          durationSec: b.repeats * b.steps.reduce((s, x) => s + x.durationSec, 0),
          steps: b.steps.map((s) => ({
            kind: s.kind,
            durationSec: s.durationSec,
            zone: s.zone.index,
            rpe: s.rpe,
            heartRate: s.heartRate,
            watts: stepWatts(s, c.input.ftp),
            beats: stepBeats(s, c.input.threshold),
          })),
        })),
        c,
      );
    }
  });

  it("scores strength sessions and logs", () => {
    for (const c of loadGolden("library/strength").cases) {
      if (c.name.startsWith("session-")) {
        const s = lib.strengthSession(c.input.id)!;
        expectParity({ durationMinutes: strengthMinutes(s), estimatedTSS: estimatedTSS(s), averageRPE: averageRPE(s) }, c);
      } else if (c.name.startsWith("log-")) {
        const template = c.input.templateID ? lib.strengthSession(c.input.templateID) : undefined;
        expectParity({ tss: strengthLogLoad(c.input.log, template, c.input.calibration) }, c);
      } else {
        expectParity({ id: closestStrength(lib, c.input.tss, c.input.phase)?.id }, c);
      }
    }
  });
});
