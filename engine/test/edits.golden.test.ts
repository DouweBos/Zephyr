// Parity with ZephyrKit's plan edits, custom swaps, suggestions, milestones and profile helpers
// (Golden/PlanEditsGoldenTests.swift).
import { describe, it } from "vitest";
import {
  activeBias,
  activeBreak,
  alternatives,
  applyCustomSwap,
  biasIsNeutral,
  biasSummary,
  blockEnd,
  breakDays,
  catalog,
  checkIn,
  feelingOn,
  customSwapPreview,
  customTemplate,
  defaultProfile,
  endBreak,
  endLimiterIfBlockOver,
  Library,
  leaningOn,
  limiterOn,
  moveSession,
  nextAlternative,
  nextMilestone,
  ongoingBreak,
  PlanEditError,
  planChoiceNeeded,
  planSummary,
  rampCovers,
  rampIsEasy,
  rampLength,
  rampScaled,
  rampShare,
  rampStartShare,
  recordSoreness,
  returnRamp,
  revertSwap,
  scheduleWorkout,
  setBiasAmount,
  setBiasIntensity,
  setBiasUntil,
  skipSession,
  startBreak,
  swapWarningMessage,
  templateIdOf,
  variantOf,
  zoneDeltaSeconds,
  templateZoneSeconds,
  type AthleteProfile,
  type CustomSwapPreview,
  type EngineContext,
  type SwapWarning,
  type TrainingBias,
  type TrainingWeek,
  type WorkoutTemplate,
} from "../src/index";
import { expectParity, goldenContext, loadGolden } from "./support/golden";

const CUSTOMS = [
  ["custom-g1", "VO2 fives", "wu10 5x(3@115, 3@50) cd8"],
  ["custom-g2", "Long VO2", "wu10 6x(3@115, 3@50) cd8"],
  ["custom-g3", "Spin", "45@60"],
  ["custom-g4", "Over-unders", "wu15 4x(2@95, 1@110, 2@95, 1@110, 4@55) cd10"],
  ["custom-g5", "Ramp it", "wu10@40-75 ramp20@70-110 10@~60 cd8@60-40"],
  ["custom-g6", "Big day", "wu10 3x(20@95, 5@55) 60@70 cd10"],
].map(([id, name, notation]) => customTemplate({ id: id!, name: name!, notation: notation!, notes: "", updatedAt: "2001-01-01T00:00:00Z" })!);

const lib = new Library(catalog).register(CUSTOMS);

const warning = (w: SwapWarning) => ({ ...w, message: swapWarningMessage(w) });

function attempt(edit: () => TrainingWeek) {
  try {
    return { week: edit() };
  } catch (e) {
    if (!(e instanceof PlanEditError)) throw e;
    return { error: e.reason, message: e.message };
  }
}

const preview = (p: CustomSwapPreview) => ({
  ...p,
  warnings: p.warnings.map(warning),
  zoneDeltaSeconds: zoneDeltaSeconds(p),
});

describe("plan edits parity", () => {
  it("skips, moves, schedules and swaps", () => {
    const file = loadGolden("planning/edits");
    for (const c of file.cases) {
      const ctx = goldenContext(file, lib);
      const i = c.input;
      const week: TrainingWeek = i.week;
      const profile: AthleteProfile = i.profile;
      const session = week.sessions.find((s) => s.id === i.session)!;
      const template = lib.template(i.template)!;
      let schedule;
      try {
        const r = scheduleWorkout(ctx, template, i.day, week, profile, i.today);
        schedule = { week: r.week, sessionID: r.sessionID, warnings: r.warnings.map(warning) };
      } catch (e) {
        if (!(e instanceof PlanEditError)) throw e;
        schedule = { error: e.reason, message: e.message };
      }
      const moved = attempt(() => moveSession(ctx, session.id, i.day, week, profile, i.today, i.reason));
      const swapped = applyCustomSwap(ctx, template, session.id, week, profile);
      const current = lib.template(templateIdOf(session.kind));
      const variant = variantOf(session.kind) ?? "outdoor";
      expectParity(
        {
          skip: attempt(() => skipSession(ctx, session.id, week, i.reason)),
          move: moved,
          moveReverted: moved.week ? revertSwap(ctx, session.id, moved.week) : undefined,
          schedule,
          preview: preview(customSwapPreview(ctx, template, session, week, profile)),
          swapped,
          swappedReverted: revertSwap(ctx, session.id, swapped),
          alternatives: current ? alternatives(ctx, current, i.minutes, variant).map((t) => t.id) : undefined,
          next: current ? nextAlternative(ctx, current, i.minutes, variant)?.id : undefined,
        },
        c,
      );
    }
  });

  it("previews custom swaps and counts time in zones", () => {
    const file = loadGolden("planning/custom-swaps");
    for (const c of file.cases) {
      const ctx = goldenContext(file, lib);
      const i = c.input;
      const template: WorkoutTemplate = lib.template(i.template)!;
      if (c.name.startsWith("zones-")) {
        expectParity({ indoor: templateZoneSeconds(template, "indoor"), outdoor: templateZoneSeconds(template, "outdoor") }, c);
        continue;
      }
      const week: TrainingWeek = i.week;
      const session = week.sessions.find((s) => s.id === i.session)!;
      const swapped = applyCustomSwap(ctx, template, session.id, week, i.profile);
      const twice = applyCustomSwap(ctx, lib.template("custom-g3")!, session.id, swapped, i.profile);
      expectParity(
        {
          preview: preview(customSwapPreview(ctx, template, session, week, i.profile)),
          swapped,
          twice,
          reverted: revertSwap(ctx, session.id, twice),
        },
        c,
      );
    }
  });

  it("names the next milestone and asks which plan to keep", () => {
    const file = loadGolden("planning/milestones");
    const ctx = goldenContext(file);
    for (const c of file.cases) {
      const i = c.input;
      if (c.name.startsWith("milestone-")) {
        expectParity(nextMilestone(ctx, i.plan, i.today) ?? {}, c);
      } else {
        expectParity({ needed: planChoiceNeeded(i.local, i.remote), ...planSummary(i.local) }, c);
      }
    }
  });

  it("keeps the profile's nudges, breaks, check-ins and limiter", () => {
    const file = loadGolden("planning/profile");
    for (const c of file.cases) {
      const ctx: EngineContext = goldenContext(file);
      const i = c.input;
      if (c.name.startsWith("bias-")) {
        let bias: TrainingBias = { nudges: {} };
        const states: TrainingBias[] = [];
        for (const step of i.steps) {
          if (step.op === "amount") bias = setBiasAmount(bias, step.focus, step.step);
          else if (step.op === "intensity") bias = setBiasIntensity(bias, step.focus, step.step);
          else bias = setBiasUntil(bias, step.until ?? undefined);
          states.push(bias);
        }
        const n = Number(c.name.slice(5));
        const monday = ctx.cal.startOfWeek("2025-12-29T12:00:00Z");
        expectParity(
          {
            states,
            summary: biasSummary(bias),
            neutral: biasIsNeutral(bias),
            active: activeBias(bias, i.week),
            leaning: leaningOn(bias, i.limiter ?? undefined),
            blockEnd: blockEnd(ctx, ctx.cal.addDays(monday, -7 * (n % 9)), i.week),
          },
          c,
        );
        continue;
      }
      let profile: AthleteProfile = defaultProfile(ctx);
      const states: unknown[] = [];
      for (const step of i.steps) {
        if (step.op === "startBreak") profile = startBreak(ctx, profile, step.reason, step.when);
        else if (step.op === "endBreak") profile = endBreak(ctx, profile, step.when);
        else if (step.op === "checkIn") profile = checkIn(ctx, profile, step.feeling, step.when);
        else if (step.op === "soreness") profile = recordSoreness(ctx, profile, step.answer, step.when);
        else {
          profile = { ...profile, trainsLimiter: true, limiterFocus: step.focus, limiterUntil: step.until };
          profile = endLimiterIfBlockOver(profile, step.when).profile;
        }
        states.push({
          breaks: profile.breaks,
          checkIns: profile.checkIns,
          soreness: profile.soreness,
          trainsLimiter: profile.trainsLimiter,
          limiterFocus: profile.limiterFocus,
          limiterUntil: profile.limiterUntil,
          limiterEnded: profile.limiterEnded,
        });
      }
      const ramp = returnRamp(ctx, profile);
      const range = (a: number, b: number) => Array.from({ length: b - a + 1 }, (_, k) => a + k);
      expectParity(
        {
          states,
          breakDays: breakDays(ctx, profile, i.today),
          active: activeBreak(ctx, profile, i.today),
          ongoing: ongoingBreak(profile),
          ramp: ramp && {
            start: ramp.start,
            daysOff: ramp.daysOff,
            length: rampLength(ramp),
            startShare: rampStartShare(ramp),
            shares: range(-1, 22).map((d) => rampShare(ctx, ramp, ctx.cal.addDays(ramp.start, d)) ?? null),
            easy: range(-1, 22).map((d) => rampIsEasy(ctx, ramp, ctx.cal.addDays(ramp.start, d))),
            scaled: rampScaled(ctx, ramp, 500, ctx.cal.startOfWeek(ramp.start)),
            covers: range(-4, 4).map((w) => rampCovers(ctx, ramp, ctx.cal.startOfWeek(ctx.cal.addDays(ramp.start, 7 * w)))),
          },
          feeling: feelingOn(ctx, profile, i.today),
          limiter: limiterOn(profile, i.today),
        },
        c,
      );
    }
  });
});
