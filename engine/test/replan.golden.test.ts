// Parity with ZephyrKit's replanner and readiness advice (Golden/ReplanGoldenTests.swift).
import { describe, it } from "vitest";
import {
  addedExtraMinutes,
  addedLoad,
  addedLoadMessage,
  applyAddedLoad,
  catalog,
  customTemplate,
  freePart,
  harderNudgesPaused,
  Library,
  needsRecovery,
  readinessMove,
  readinessMoveMessage,
  replan,
  verdict,
} from "../src/index";
import { expectParity, goldenContext, loadGolden } from "./support/golden";

/** The library with the custom workout ReplanGoldenTests registers. */
function libraryWithCustom(): Library {
  const vo2 = customTemplate({
    id: "custom-golden-vo2",
    name: "VO2 fives",
    notation: "wu10 5x(3@115, 3@50) cd8",
    notes: "",
    updatedAt: "2001-01-01T00:00:00Z",
  });
  return new Library(catalog).register(vo2 ? [vo2] : []);
}

describe("replan parity", () => {
  for (const name of ["planning/replan-scenarios", "planning/replan-seeded"]) {
    it(`replans ${name.split("-").pop()} weeks`, () => {
      const file = loadGolden(name);
      const lib = libraryWithCustom();
      for (const c of file.cases) {
        const ctx = goldenContext(file, lib);
        const i = c.input;
        const out = replan(ctx, i.week, i.activities, i.today, i.profile, { tired: i.tired, readiness: i.readiness ?? undefined });
        expectParity(out, c);
      }
    });
  }

  it("judges rides against their sessions", () => {
    const file = loadGolden("planning/verdicts");
    for (const c of file.cases) {
      const { activity, session } = c.input;
      expectParity(
        { verdict: verdict(activity, session), needsRecovery: needsRecovery(activity), freePart: freePart(activity, session) },
        c,
      );
    }
  });

  it("offers readiness's move and longer ride, and pauses harder nudges", () => {
    const file = loadGolden("planning/readiness-advice");
    for (const c of file.cases) {
      const ctx = goldenContext(file);
      const i = c.input;
      const move = readinessMove(ctx, i.week, i.today, i.readiness, i.profile);
      const added = addedLoad(ctx, i.week, i.today, i.feeling, i.readiness, i.profile);
      const start = ctx.cal.startOfWeek(i.week.start);
      expectParity(
        {
          move: move && { session: move.session.id, day: move.day, message: readinessMoveMessage(ctx, move) },
          added: added && {
            session: added.session.id,
            template: added.template.id,
            variant: added.variant,
            extraMinutes: addedExtraMinutes(added),
            message: addedLoadMessage(added),
            week: applyAddedLoad(added, i.week),
          },
          paused: [0, 1, 2, 3, 4, 5, 6].map((d) =>
            harderNudgesPaused(ctx, ctx.cal.addDays(start, d), i.profile, i.lowReadiness ?? undefined),
          ),
        },
        c,
      );
    }
  });
});
