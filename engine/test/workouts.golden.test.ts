// Parity with ZephyrKit's workout files (Golden/WorkoutFilesGoldenTests.swift).
import { describe, it } from "vitest";
import {
  customTemplate,
  importSteps,
  importWorkout,
  kindTitle,
  plannedWorkout,
  previewWorkout,
  tss,
  durationSec,
  WorkoutImportError,
  zwoFileName,
  zwoXML,
} from "../src/index";
import { fixtureBytes } from "./support/fixtures";
import { expectParity, goldenContext, loadGolden } from "./support/golden";

function bytesOf(input: { fixture?: string; text?: string; base64?: string }): Uint8Array {
  if (input.fixture !== undefined) return fixtureBytes(input.fixture);
  if (input.base64 !== undefined) return new Uint8Array(Buffer.from(input.base64, "base64"));
  return new Uint8Array(Buffer.from(input.text ?? "", "utf8"));
}

describe("workout files parity", () => {
  it("imports every fixture and seeded file", () => {
    const file = loadGolden("workouts/import");
    for (const c of file.cases) {
      let actual: unknown;
      try {
        const imported = importWorkout(bytesOf(c.input), c.input.fileName, c.input.context);
        const template = customTemplate({
          id: "custom-golden",
          name: imported.name,
          notation: imported.notation,
          notes: imported.description,
          updatedAt: "",
        });
        actual = {
          ...imported,
          steps: importSteps(imported),
          category: template?.category,
          kindTitle: template ? kindTitle(template) : undefined,
          indoorSec: template ? durationSec(template, "indoor") : undefined,
          tss: template ? tss(template, "indoor") : undefined,
        };
      } catch (error) {
        if (!(error instanceof WorkoutImportError)) throw error;
        actual = { error: error.toJSON() };
      }
      expectParity(actual, c);
    }
  });

  it("exports every workout as .zwo and for delivery", () => {
    const file = loadGolden("workouts/export");
    const ctx = goldenContext(file);
    for (const c of file.cases) {
      const { template, ftp, variant, session } = c.input;
      const xml = zwoXML(template, ftp, variant);
      let back: ReturnType<typeof importWorkout> | undefined;
      try {
        back = importWorkout(new Uint8Array(Buffer.from(xml, "utf8")), "x.zwo", { ftp, maxHeartRate: 190, thresholdHeartRate: 171 });
      } catch {
        back = undefined;
      }
      expectParity(
        {
          xml,
          fileName: zwoFileName(ctx, session, template),
          readBack: back?.notation,
          readBackNotes: back?.notes,
          planned: plannedWorkout(ctx, session, template, ftp, variant),
          plannedDefault: plannedWorkout(ctx, session, template, ftp),
        },
        c,
      );
    }
  });

  it("previews drafts from the builder", () => {
    const file = loadGolden("workouts/preview");
    for (const c of file.cases) {
      const preview = previewWorkout(c.input.workout, c.input.variant);
      // The served expansion and the builder's blocks came after the Swift these goldens were frozen from.
      const frozen = preview && (({ notation: _n, blocks: _b, workout: _w, ...rest }) => rest)(preview);
      expectParity(frozen ?? { none: true }, c);
    }
  });
});
