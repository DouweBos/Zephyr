// The apps' plan flows (TrainingStore, AppSession's plan commands) as the engine runs them.
import { describe, expect, it } from "vitest";
import {
  acceptAddedLoad,
  alternatives,
  durationMinutes,
  nextAlternative,
  addedLoad,
  applyTrainingBias,
  changedWeeks,
  recordCheckIn,
  completeOnboarding,
  currentWeek,
  endPlanBreak,
  extendPlan,
  isRideKind,
  NO_BIAS,
  refreshPlan,
  restoreWeeks,
  revertSessionSwap,
  setBiasAmount,
  setBiasIntensity,
  setSessionVariant,
  setTrainsLimiter,
  shuffleSession,
  startPlanBreak,
  swapForWorkout,
  swapSession,
  templateIdOf,
  type TrainingState,
  updateProfile,
  variantOf,
  weatherSwapReason,
} from "../src/index";
import { activity, at, ctxAt, day, firstKey, hours, monday, sam } from "./support/planning";

const inputs = { activities: [], fitness: 55 };
const state = (now = monday): TrainingState => ({ profile: sam, onboarded: true, plan: extendPlan(ctxAt(now), undefined, sam, 55, now) });

describe("orchestration", () => {
  it("onboarding plans from scratch and stamps the profile", () => {
    const ctx = ctxAt(at(monday, hours(10)));
    const s = completeOnboarding(ctx, { ...sam, ftpOverride: 250 }, 40);
    expect(s.onboarded).toBe(true);
    expect(s.profile.updatedAt).toBe(ctx.now);
    expect(s.profile.ftpSetAt).toBe(ctx.now);
    expect(s.plan).toEqual(extendPlan(ctxAt(ctx.now), undefined, { ...sam, ftpOverride: 250 }, 40, ctx.now));
  });

  it("a settings change regenerates from today, and an FTP change stamps when", () => {
    const ctx = ctxAt(day(2));
    const s = state();
    const next = updateProfile(ctx, s, (p) => ({ ...p, weeklyHours: 5, ftpOverride: 240 }), 55);
    expect(next.profile.ftpSetAt).toBe(ctx.now);
    expect(next.plan.weeks[0]!.sessions.filter((x) => x.date < day(2))).toEqual(s.plan.weeks[0]!.sessions.filter((x) => x.date < day(2)));
    expect(next.plan).not.toEqual(s.plan);
    const offboarded = updateProfile(ctx, { ...s, onboarded: false }, (p) => ({ ...p, weeklyHours: 5 }), 55);
    expect(offboarded.plan).toBe(s.plan);
  });

  it("refreshPlan marks rides and the tired replan eases today", () => {
    const s = state();
    const key = firstKey(currentWeek(ctxAt(), s.plan)!);
    const ctx = ctxAt(at(key.date, 3600));
    const tired = refreshPlan(ctx, s, inputs, true);
    expect(tired.changes.length).toBe(1);
    expect(tired.state.plan.weeks.flatMap((w) => w.sessions).find((x) => x.id === key.id)?.isKey).toBe(false);
    const done = activity("x", at(key.date, hours(18)), key.durationMinutes * 60, { tss: key.plannedTSS, plannedSessionID: key.id });
    const ridden = refreshPlan(ctxAt(at(key.date, hours(20))), s, { ...inputs, activities: [done] });
    expect(ridden.state.plan.weeks.flatMap((w) => w.sessions).find((x) => x.id === key.id)?.status).toBe("completed");
  });

  it("refreshPlan ends the limiter at its block's end", () => {
    const s = { ...state(), profile: { ...sam, trainsLimiter: true, limiterFocus: "vo2max" as const, limiterUntil: monday } };
    const r = refreshPlan(ctxAt(day(1)), s, inputs);
    expect(r.state.profile.limiterEnded).toBe(true);
    expect(r.state.profile.trainsLimiter).toBeUndefined();
  });

  it("a tired check-in replans only with harder nudges this week", () => {
    const plain = recordCheckIn(ctxAt(at(monday, hours(8))), state(), 2, inputs);
    expect(plain.state.plan).toEqual(state().plan);
    expect(Object.keys(plain.state.profile.checkIns ?? {}).length).toBe(1);
    const harder = setBiasIntensity(setBiasIntensity(NO_BIAS, "vo2max", 2), "threshold", 2);
    const shaped = applyTrainingBias(ctxAt(), state(), harder, 55).state;
    expect(currentWeek(ctxAt(), shaped.plan)!.sessions.some((x) => x.nudgedHarder)).toBe(true);
    const eased = recordCheckIn(ctxAt(at(monday, hours(8))), shaped, 2, inputs);
    expect(eased.changes.length).toBeGreaterThan(0);
  });

  it("shaping training says which days changed, and neutral clears it", () => {
    const r = applyTrainingBias(ctxAt(day(2)), state(), setBiasAmount(NO_BIAS, "threshold", 2), 55);
    expect(r.state.profile.trainingBias?.nudges.threshold?.amount).toBe(2);
    expect(r.days.every((d) => d.date >= day(2))).toBe(true);
    expect(applyTrainingBias(ctxAt(day(2)), r.state, NO_BIAS, 55).state.profile.trainingBias).toBeUndefined();
  });

  it("a break pauses the week and ending it ramps back", () => {
    const sick = startPlanBreak(ctxAt(at(day(1), hours(9))), state(), "sick", inputs);
    expect(sick.changes.some((c) => c.message === "Your plan is paused while you're sick.")).toBe(true);
    const back = endPlanBreak(ctxAt(at(day(8), hours(9))), sick.state, inputs);
    expect(back.state.profile.breaks?.[0]?.end).toBeDefined();
  });

  it("train my limiter runs to the block's end", () => {
    const on = setTrainsLimiter(ctxAt(day(10)), state(), true, "threshold", 55);
    expect(on.profile).toMatchObject({ trainsLimiter: true, limiterFocus: "threshold", limiterUntil: day(28) });
    const off = setTrainsLimiter(ctxAt(day(10)), on, false, undefined, 55);
    expect(off.profile.trainsLimiter).toBeUndefined();
    expect(off.profile.limiterUntil).toBeUndefined();
  });

  it("swaps, shuffles, variants and custom swaps change one week and undo", () => {
    const ctx = ctxAt();
    const s = state();
    const ride = currentWeek(ctx, s.plan)!.sessions.find((x) => isRideKind(x.kind) && variantOf(x.kind) === "outdoor")!;
    const indoor = swapSession(ctx, s, { kind: "indoor" }, ride.id, "Asked to ride indoors");
    expect(changedWeeks(s.plan, indoor.plan).length).toBe(1);
    expect(revertSessionSwap(ctx, indoor, ride.id).plan).toEqual(s.plan);
    expect(restoreWeeks(ctx, indoor, changedWeeks(s.plan, indoor.plan)).plan).toEqual(s.plan);
    const shuffled = shuffleSession(ctx, s, ride.id);
    expect(shuffled.next).toBeDefined();
    expect(templateIdOf(shuffled.state.plan.weeks[0]!.sessions.find((x) => x.id === ride.id)!.kind)).toBe(shuffled.next!.id);
    expect(variantOf(setSessionVariant(ctx, s, ride.id, "indoor").plan.weeks[0]!.sessions.find((x) => x.id === ride.id)!.kind)).toBe("indoor");
    const vo2 = ctx.lib.templates("vo2max")[0]!;
    const swapped = swapForWorkout(ctx, s, ride.id, vo2);
    expect(swapped.state.plan.weeks[0]!.sessions.find((x) => x.id === ride.id)?.swap?.kind).toBe("custom");
    expect(weatherSwapReason({ issues: [{ kind: "rain", chance: 0.8 }], hours: [] })).toBe("80% chance of rain");
    expect(weatherSwapReason({ issues: [], hours: [] })).toBe("weather");
  });

  it("an accepted longer ride goes into this week", () => {
    const profile = { ...sam, availability: { "1": 0, "2": 150, "3": 150, "4": 150, "5": 150, "6": 180, "7": 150 } };
    const s = { ...state(), profile, plan: extendPlan(ctxAt(), undefined, profile, 55, monday) };
    const week = currentWeek(ctxAt(), s.plan)!;
    const easy = week.sessions.find((x) => isRideKind(x.kind) && !x.isKey)!;
    const ctx = ctxAt(at(easy.date, hours(7)));
    const added = addedLoad(ctx, week, ctx.now, 5, "ready", profile);
    if (!added) return;
    const next = acceptAddedLoad(ctx, s, added);
    expect(next.plan.weeks[0]!.sessions.find((x) => x.id === added.session.id)!.durationMinutes).toBeGreaterThan(added.session.durationMinutes);
  });
});

describe("another like this", () => {
  it("shuffleCyclesThroughSimilarWorkouts", () => {
    const ctx = ctxAt();
    const start = ctx.lib.template("ss-2x20")!;
    const minutes = durationMinutes(start);
    const seen = [start.family];
    let current = start;
    for (let i = 0; i < 4; i++) {
      const next = nextAlternative(ctx, current, minutes, "outdoor")!;
      expect(next.category).toBe("sweetSpot");
      expect(durationMinutes(next)).toBeLessThanOrEqual(minutes + 5);
      expect(seen).not.toContain(next.family);
      seen.push(next.family);
      current = next;
    }
    expect(alternatives(ctx, ctx.lib.template("test-ramp")!, 40, "indoor")).toEqual([]);
  });
});
