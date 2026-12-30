// Zone nudges, readiness advice, the rider's limiter and durability work (spec/engine/zone-nudges.md, readiness.md,
// rider-profile.md, fitness-tests.md, week-planner.md, replanning.md), ported from ZoneNudgeTests.swift,
// ReadinessAdviceTests.swift, RiderProfileTests.swift and DurabilityWorkTests.swift.
import { describe, expect, it } from "vitest";
import {
  ADDED_MINUTES_CAP,
  ADDED_SHARE_CAP,
  addedExtraMinutes,
  addedLoad,
  applyAddedLoad,
  activeBias,
  type AthleteProfile,
  biasAmount,
  biasIntensity,
  biasIsNeutral,
  blockEnd,
  cappedBias,
  checkIn,
  cyclePosition,
  DIMENSION_INFO,
  DURABILITY_TARGET,
  durabilityTemplate,
  durationMinutes,
  endLimiterIfBlockOver,
  extendPlan,
  FEELING,
  focusCategories,
  intensityFactor,
  isStrengthKind,
  keyCategories,
  leaningOn,
  limiterOn,
  makeBias,
  minutesOn,
  NO_BIAS,
  type NudgeFocus,
  nudgedRotation,
  phasesForCycle,
  type PlannedSession,
  planDayChanges,
  planWeek,
  priorWork,
  readinessMove,
  readinessMoveMessage,
  regenerateCurrentWeek,
  replan,
  rideKind,
  sessionsOn,
  setBiasAmount,
  setBiasIntensity,
  setBiasUntil,
  type TrainingBias,
  type TrainingFocus,
  type TrainingPhase,
  type TrainingPlan,
  templateIdOf,
  tss,
  updatePlan,
  WEEKDAY_TITLES,
  weekDays,
  weekPlannedTSS,
  harderNudgesPaused,
  fromMs,
} from "../src/index";
import { athlete, at, cal, ctx, day, dayIndex, firstKey, hours, keys, monday, sam, templateOf } from "./support/planning";

const FOCUSES: TrainingFocus[] = ["gettingStarted", "comeback", "allRound", "climbing", "sprint", "endurance"];
const PHASES: TrainingPhase[] = ["base", "build", "recovery"];
const pos = (cycle: number, weekInCycle: number, phase: TrainingPhase) => ({ cycle, weekInCycle, phase });
const loadingWeek = (phase: TrainingPhase) => (phase === "recovery" ? 4 : phase === "build" ? 3 : 1);

function shaped(change: (b: TrainingBias) => TrainingBias = (b) => b, focus: TrainingFocus = "allRound"): AthleteProfile {
  return { ...sam, focus, trainingBias: change(NO_BIAS) };
}
const amounts = (...pairs: [NudgeFocus, number][]) => (b: TrainingBias) => pairs.reduce((acc, [f, n]) => setBiasAmount(acc, f, n), b);
const intensities = (...pairs: [NudgeFocus, number][]) => (b: TrainingBias) =>
  pairs.reduce((acc, [f, n]) => setBiasIntensity(acc, f, n), b);

/** Twelve cycles of loading weeks, each planned on its own so rotation memory doesn't mask the bias. */
function keySessions(profile: AthleteProfile, phase: TrainingPhase = "build", cycles = 12): PlannedSession[] {
  const out: PlannedSession[] = [];
  for (let cycle = 1; cycle <= cycles; cycle++) {
    for (let week = 1; week <= 3; week++) {
      const position = cyclePosition(ctx, day(((cycle - 1) * 4 + week - 1) * 7), monday);
      if (position.phase !== phase) continue;
      const planned = planWeek(ctx, monday, position, 450, profile);
      out.push(...planned.sessions.filter((s) => s.isKey && templateOf(ctx, s)?.test === undefined));
    }
  }
  return out;
}

function share(focus: NudgeFocus, sessions: PlannedSession[]): number {
  const cats = focusCategories(focus);
  return sessions.filter((s) => {
    const t = templateOf(ctx, s);
    return t ? cats.includes(t.category) : false;
  }).length / sessions.length;
}
const kinds = (sessions: PlannedSession[]) => sessions.map((s) => s.kind);

describe("zone nudges", () => {
  it("moreOfAFocusRaisesItsShareAndLessLowersIt", () => {
    const plain = share("threshold", keySessions(shaped()));
    const more = share("threshold", keySessions(shaped(amounts(["threshold", 2]))));
    const less = share("threshold", keySessions(shaped(amounts(["threshold", -1]))));
    expect(more).toBeGreaterThan(plain);
    expect(plain).toBeGreaterThan(less);
    const noVO2 = share("vo2max", keySessions(shaped(amounts(["vo2max", -2]))));
    const lessVO2 = share("vo2max", keySessions(shaped(amounts(["vo2max", -1]))));
    const plainVO2 = share("vo2max", keySessions(shaped()));
    expect(noVO2).toBeGreaterThan(0);
    expect(noVO2).toBeLessThanOrEqual(plainVO2);
    expect(lessVO2).toBeLessThan(plainVO2);
  });

  it("aNudgeOnlyMovesSessionsTowardsWhatItAsks", () => {
    for (const focus of ["threshold", "vo2max", "anaerobic"] as NudgeFocus[]) {
      const cats = focusCategories(focus);
      for (const step of [-2, 1, 2]) {
        for (const trainingFocus of FOCUSES) {
          for (const phase of ["base", "build"] as TrainingPhase[]) {
            const plain = keySessions(shaped(undefined, trainingFocus), phase, 4);
            const nudged = keySessions(shaped(amounts([focus, step]), trainingFocus), phase, 4);
            expect(nudged.length).toBe(plain.length);
            let moved = 0;
            plain.forEach((before, i) => {
              const was = templateOf(ctx, before)?.category;
              const now = templateOf(ctx, nudged[i]!)?.category;
              if (!was || !now || was === now) return;
              if (focus === "vo2max" && step <= -2 && now === "vo2max") return;
              moved++;
              expect(cats).toContain(step > 0 ? now : was);
            });
            const phaseCategories = keyCategories(trainingFocus, phase);
            const inPhase = phaseCategories.some((c) => cats.includes(c));
            const keepsAll = focus === "vo2max" && step <= -2;
            if (inPhase && Math.abs(step) === 2 && !keepsAll && new Set(phaseCategories).size > 1) {
              expect(moved, `${trainingFocus} ${phase} ${focus} ${step}`).toBeGreaterThan(0);
            }
          }
        }
      }
    }
  });

  it("trainMyLimiterIsOffByDefaultAndPlansLikeOneStepMore", () => {
    const known = { ...sam, limiterFocus: "threshold" as const };
    expect(kinds(keySessions(known))).toEqual(kinds(keySessions(sam)));
    const limited = { ...known, trainsLimiter: true };
    expect(kinds(keySessions(limited))).toEqual(kinds(keySessions(shaped(amounts(["threshold", 1])))));
    expect(share("threshold", keySessions(limited))).toBeGreaterThan(share("threshold", keySessions(sam)));
  });

  it("trainMyLimiterKeepsTheSafetyRules", () => {
    for (const phase of PHASES) {
      for (const focus of ["threshold", "vo2max", "anaerobic"] as NudgeFocus[]) {
        const limited = { ...sam, trainsLimiter: true, limiterFocus: focus };
        const position = pos(2, loadingWeek(phase), phase);
        const plain = planWeek(ctx, monday, position, 450, sam);
        const week = planWeek(ctx, monday, position, 450, limited);
        expect(keys(week).length).toBe(keys(plain).length);
        expect(week.targetTSS).toBe(plain.targetTSS);
        expect(weekPlannedTSS(week)).toBeLessThanOrEqual(Math.max(weekPlannedTSS(plain), 450) * 1.1);
        if (phase === "recovery") expect(keys(week).every((s) => s.durationMinutes <= 50)).toBe(true);
        if (phase === "base" && focus === "vo2max") {
          expect(week.nudgeNotes).toEqual(["No VO2max in base weeks: more starts with build."]);
        }
      }
    }
  });

  it("harderAndEasierPickWithinTheCategory", () => {
    const meanIF = (step: number) => {
      const vo2 = keySessions(shaped(intensities(["vo2max", step])))
        .map((s) => templateOf(ctx, s))
        .filter((t) => t?.category === "vo2max");
      expect(vo2.length).toBeGreaterThan(0);
      return vo2.reduce((a, t) => a + intensityFactor(t!, "indoor"), 0) / vo2.length;
    };
    const easier = meanIF(-2), plain = meanIF(0), harder = meanIF(2);
    expect(harder).toBeGreaterThan(plain);
    expect(plain).toBeGreaterThan(easier);
  });

  const extremes: TrainingBias[] = [
    makeBias({
      threshold: { amount: 2, intensity: 2 },
      vo2max: { amount: 2, intensity: 2 },
      anaerobic: { amount: 2, intensity: 2 },
      endurance: { amount: -2, intensity: 0 },
      strength: { amount: 1, intensity: 0 },
    }),
    makeBias({
      threshold: { amount: -2, intensity: -2 },
      vo2max: { amount: -2, intensity: -2 },
      anaerobic: { amount: -2, intensity: -2 },
      endurance: { amount: 2, intensity: 0 },
      strength: { amount: -2, intensity: 0 },
    }),
  ];

  it("safetyRulesHoldUnderExtremeNudges", () => {
    for (const phase of PHASES) {
      for (const extreme of extremes) {
        for (const focus of FOCUSES) {
          const plain = { ...sam, focus };
          const nudged = { ...plain, trainingBias: extreme };
          const position = pos(2, loadingWeek(phase), phase);
          const before = planWeek(ctx, monday, position, 450, plain);
          const week = planWeek(ctx, monday, position, 450, nudged);
          const keyDays = keys(week).map((s) => dayIndex(s.date)).sort((a, b) => a - b);
          expect(keyDays.length).toBe(keys(before).length);
          for (let i = 1; i < keyDays.length; i++) expect(keyDays[i]! - keyDays[i - 1]!).toBeGreaterThan(1);
          for (const d of weekDays(ctx, week)) {
            const used = sessionsOn(ctx, week, d).reduce((a, s) => a + s.durationMinutes, 0);
            expect(used).toBeLessThanOrEqual(minutesOn(nudged, cal.weekday(d)) + 5);
          }
          for (const s of week.sessions.filter((s) => isStrengthKind(s.kind))) expect(keyDays).not.toContain(dayIndex(s.date) + 1);
          expect(week.targetTSS).toBe(450);
          expect(weekPlannedTSS(week)).toBeLessThanOrEqual(Math.max(weekPlannedTSS(before), 450) * 1.1);
          if (phase === "recovery") {
            expect(keys(week).every((s) => s.durationMinutes <= 50)).toBe(true);
            expect(keys(week).length).toBe(1);
          }
        }
      }
    }
  });

  it("intensityTargetsStayTheCategorys", () => {
    for (const s of keySessions(shaped(intensities(["threshold", 2], ["vo2max", 2])))) {
      const t = templateOf(ctx, s);
      expect(t).toBeDefined();
      expect(ctx.lib.template(t!.id)).toBe(t);
    }
  });

  it("aRuleThatWinsSaysWhy", () => {
    const onRamp = shaped((b) => setBiasIntensity(setBiasAmount(b, "threshold", -2), "threshold", 2), "gettingStarted");
    const week = planWeek(ctx, monday, pos(1, 4, "recovery"), 250, onRamp);
    expect(keys(week).length).toBe(1);
    expect(week.nudgeNotes).toContain("Kept one sweet spot session: recovery weeks keep one short quality session.");
    expect(week.nudgeNotes?.some((n) => n.startsWith("Recovery week stays easy"))).toBe(true);
    const base = pos(1, 1, "base");
    const moreVO2 = planWeek(ctx, monday, base, 450, shaped(amounts(["vo2max", 2])));
    expect(moreVO2.nudgeNotes).toEqual(["No VO2max in base weeks: more starts with build."]);
    expect(moreVO2.sessions.some((s) => templateOf(ctx, s)?.category === "vo2max")).toBe(false);
    expect(planWeek(ctx, monday, base, 450, sam).nudgeNotes).toBeUndefined();
  });

  it("aRotationKeepsTwoKindsOfHardSession", () => {
    const notes: string[] = [];
    const bias = amounts(["threshold", -2], ["vo2max", -2], ["anaerobic", -2])(NO_BIAS);
    const rotation = nudgedRotation(["vo2max", "threshold", "anaerobic", "threshold"], bias, "build", notes);
    expect(new Set(rotation).size).toBe(2);
    expect(notes.length).toBeGreaterThan(0);
    expect(notes.every((n) => n.startsWith("Kept some"))).toBe(true);
    expect(nudgedRotation(["sweetSpot", "tempo"], NO_BIAS, "base", [])).toEqual(["sweetSpot", "tempo"]);
  });

  it("enduranceAndStrengthNudgesMoveTheLongRideAndStrength", () => {
    const base = pos(1, 1, "base");
    const longRide = (step: number) =>
      planWeek(ctx, monday, base, 300, shaped(amounts(["endurance", step]))).sessions.find((s) => s.note === "Long ride")?.durationMinutes ?? 0;
    expect(longRide(2)).toBeGreaterThan(longRide(0));
    expect(longRide(0)).toBeGreaterThan(longRide(-2));
    const strength = (step: number, position: ReturnType<typeof pos>) =>
      planWeek(ctx, monday, position, 450, shaped(amounts(["strength", step]))).sessions.filter((s) => isStrengthKind(s.kind)).length;
    expect(strength(-1, base)).toBe(1);
    expect(strength(-2, base)).toBe(0);
    expect(strength(1, base)).toBe(2);
    expect(strength(1, pos(1, 3, "build"))).toBe(1);
  });

  it("nudgesExpire", () => {
    const secondWeek = day(7);
    const bias = setBiasUntil(amounts(["threshold", 2], ["vo2max", -1])(NO_BIAS), secondWeek);
    expect(biasIsNeutral(activeBias(bias, monday))).toBe(false);
    expect(biasIsNeutral(activeBias(bias, secondWeek))).toBe(true);
    expect(blockEnd(ctx, monday, day(10))).toBe(day(28));
    const nudged = { ...sam, trainingBias: bias };
    for (const [start, week] of [[monday, 1], [secondWeek, 2]] as const) {
      const position = pos(2, week + 1, "build");
      const plain = planWeek(ctx, start, position, 450, sam);
      const shapedWeek = planWeek(ctx, start, position, 450, nudged);
      expect(JSON.stringify(kinds(plain.sessions)) === JSON.stringify(kinds(shapedWeek.sessions))).toBe(week === 2);
    }
  });

  it("applyingANudgeReplansOnlyForward", () => {
    const wednesday = day(2);
    let plan = extendPlan(ctx, undefined, sam, 55, monday);
    const week = structuredWeek(plan);
    const index = week.sessions.findIndex((s) => s.date < wednesday);
    if (index >= 0) week.sessions[index]!.status = "completed";
    plan = updatePlan(ctx, plan, week);
    const nudged = shaped(amounts(["threshold", 2], ["vo2max", -2]));
    const replanned = regenerateCurrentWeek(ctx, plan, nudged, 55, wednesday);
    const past = (p: TrainingPlan) => p.weeks[0]!.sessions.filter((s) => s.date < wednesday);
    expect(past(replanned)).toEqual(past(plan));
    expect(replanned.weeks.length).toBeGreaterThanOrEqual(plan.weeks.length);
    const changes = planDayChanges(ctx, plan, replanned, wednesday, 28);
    expect(changes.length).toBeGreaterThan(0);
    expect(changes.every((c) => c.date >= wednesday)).toBe(true);
  });

  it("biasSyncsWithTheProfileAndOldProfilesDecode", () => {
    const nudged = shaped((b) => setBiasIntensity(setBiasAmount(b, "strength", -1), "vo2max", -1));
    const data = JSON.stringify(nudged);
    expect(JSON.parse(data)).toEqual(nudged);
    expect(data).toContain('"vo2max"');
    const { trainingBias: _, ...plain } = sam;
    expect(JSON.parse(JSON.stringify(plain)).trainingBias).toBeUndefined();
  });

  it("stepsAreBounded", () => {
    let bias = setBiasAmount(NO_BIAS, "threshold", 9);
    bias = setBiasAmount(bias, "strength", 5);
    bias = setBiasIntensity(bias, "vo2max", -7);
    bias = setBiasIntensity(bias, "endurance", 2);
    expect(biasAmount(bias, "threshold")).toBe(2);
    expect(biasAmount(bias, "strength")).toBe(1);
    expect(biasIntensity(bias, "vo2max")).toBe(-2);
    expect(biasIntensity(bias, "endurance")).toBe(0);
    expect(setBiasAmount(bias, "threshold", 0).nudges.threshold).toBeUndefined();
  });
});

const structuredWeek = (plan: TrainingPlan) => JSON.parse(JSON.stringify(plan.weeks[0])) as TrainingPlan["weeks"][number];

describe("readiness advice", () => {
  const buildWeek = (profile: AthleteProfile = sam, weekInCycle = 3) =>
    planWeek(ctx, monday, pos(1, weekInCycle, phasesForCycle(1)[weekInCycle - 1]!), 500, profile);

  it("lowReadinessSuggestsAMoveAndNeverMovesUnasked", () => {
    const week = buildWeek();
    const key = firstKey(week);
    const today = at(key.date, hours(7));
    const move = readinessMove(ctx, week, today, "recover", sam)!;
    expect(move.session.id).toBe(key.id);
    const target = move.day!;
    expect(target > key.date).toBe(true);
    expect(readinessMoveMessage(ctx, move)).toContain(WEEKDAY_TITLES[cal.weekday(target) - 1]);
    expect(readinessMove(ctx, week, today, "steady", sam)).toBeUndefined();
    const { week: accepted } = replan(ctx, week, [], today, sam, { tired: true });
    expect(accepted.sessions.some((s) => s.isKey && s.status === "planned" && cal.isSameDay(s.date, target))).toBe(true);
  });

  it("aGreatDaySuggestsAddingLoadAndNeverAddsItUnasked", () => {
    const availability = Object.fromEntries(Object.entries(sam.availability).map(([k, v]) => [k, v === 0 ? 0 : Math.max(v!, 150)]));
    const profile = { ...sam, availability };
    const week = buildWeek(profile, 1);
    const index = week.sessions.findIndex(
      (s) => "ride" in s.kind && !s.isKey && !week.sessions.some((k) => k.isKey && cal.isSameDay(k.date, at(s.date, 86_400))),
    );
    expect(index).toBeGreaterThanOrEqual(0);
    const base = ctx.lib.template("end-75")!;
    week.sessions[index] = {
      ...week.sessions[index]!,
      kind: rideKind(base.id, "outdoor"),
      durationMinutes: durationMinutes(base),
      plannedTSS: tss(base, "outdoor"),
    };
    const easy = week.sessions[index]!;
    const today = at(easy.date, hours(7));
    const added = addedLoad(ctx, week, today, FEELING.great, "ready", profile)!;
    expect(addedExtraMinutes(added)).toBeGreaterThan(0);
    expect(addedExtraMinutes(added)).toBeLessThanOrEqual(ADDED_MINUTES_CAP);
    expect(addedExtraMinutes(added)).toBeLessThanOrEqual(easy.durationMinutes * ADDED_SHARE_CAP);
    expect(addedLoad(ctx, week, today, FEELING.good, "ready", profile)).toBeUndefined();
    expect(addedLoad(ctx, week, today, FEELING.great, "steady", profile)).toBeUndefined();
    const applied = applyAddedLoad(added, week).sessions.find((s) => s.id === easy.id)!;
    expect(applied.durationMinutes).toBe(easy.durationMinutes + addedExtraMinutes(added));
    expect(applied.plannedTSS).toBeGreaterThan(easy.plannedTSS);
    const recovery = buildWeek(profile, 4);
    expect(recovery.sessions.every((s) => addedLoad(ctx, recovery, s.date, FEELING.great, "ready", profile) === undefined)).toBe(true);
  });

  it("aTiredDayPausesHarderNudgesForThreeDays", () => {
    let profile = shaped(intensities(["vo2max", 2], ["threshold", 2], ["anaerobic", 2]));
    const week = buildWeek(profile);
    const first = week.sessions.filter((s) => s.nudgedHarder === true).sort((a, b) => (a.date < b.date ? -1 : 1))[0]!;
    expect(first).toBeDefined();
    const dayBefore = at(first.date, -86_400 + hours(8));
    profile = checkIn(ctx, profile, FEELING.tired, dayBefore);
    const { week: paused, changes } = replan(ctx, week, [], dayBefore, profile);
    const eased = paused.sessions.find((s) => s.id === first.id)!;
    expect(eased.nudgedHarder).toBeUndefined();
    expect(eased.note).toBe("Harder sessions paused for a few days");
    expect(eased.isKey).toBe(true);
    expect(changes.some((c) => c.sessionID === first.id)).toBe(true);
    expect(harderNudgesPaused(ctx, at(dayBefore, 2 * 86_400), profile, undefined)).toBe(true);
    expect(harderNudgesPaused(ctx, at(dayBefore, 3 * 86_400), profile, undefined)).toBe(false);
    expect(harderNudgesPaused(ctx, at(monday, 86_400), sam, monday)).toBe(true);
    const { checkIns: _, ...unchecked } = profile;
    const { week: kept } = replan(ctx, week, [], dayBefore, unchecked);
    expect(kept.sessions.find((s) => s.id === first.id)?.nudgedHarder).toBe(true);
  });

  it("muchMoreVO2maxIsCappedForLessTrainedRiders", () => {
    const bias = setBiasAmount(NO_BIAS, "vo2max", 2);
    const profile = { ...sam, trainingBias: bias };
    const position = pos(1, 3, "build");
    const less = planWeek(ctx, monday, position, 450, profile, { status: "lessTrained" });
    const trained = planWeek(ctx, monday, position, 450, profile, { status: "trained" });
    expect(less.nudgeNotes?.some((n) => n.startsWith("More VO2max, not much more"))).toBe(true);
    expect(trained.nudgeNotes?.some((n) => n.startsWith("More VO2max, not much more")) ?? false).toBe(false);
    expect(biasAmount(cappedBias(bias, "lessTrained", []), "vo2max")).toBe(1);
    expect(biasAmount(cappedBias(bias, "trained", []), "vo2max")).toBe(2);
  });

  it("vo2maxToNoneKeepsOneSessionABlock", () => {
    for (const focus of FOCUSES) {
      const profile = { ...sam, focus, trainingBias: setBiasAmount(NO_BIAS, "vo2max", -2) };
      const { trainingBias: _, ...plain } = profile;
      for (let cycle = 1; cycle <= 4; cycle++) {
        const count = (rider: AthleteProfile) =>
          [1, 2, 3, 4]
            .flatMap((w) => planWeek(ctx, monday, pos(cycle, w, phasesForCycle(cycle)[w - 1]!), 450, rider).sessions)
            .filter((s) => ctx.lib.template(templateIdOf(s.kind))?.category === "vo2max").length;
        const planned = count(plain), none = count(profile);
        expect(none).toBeGreaterThanOrEqual(Math.min(1, planned));
        expect(none).toBeLessThanOrEqual(planned);
      }
    }
  });
});

describe("rider profile limiter", () => {
  it("eachLimiterTrainsItsFocus", () => {
    expect(DIMENSION_INFO.neuromuscular.focus).toBe("anaerobic");
    expect(DIMENSION_INFO.anaerobic.focus).toBe("anaerobic");
    expect(DIMENSION_INFO.map.focus).toBe("vo2max");
    expect(DIMENSION_INFO.ftp.focus).toBe("threshold");
    expect(biasAmount(leaningOn(NO_BIAS, "vo2max"), "vo2max")).toBe(1);
    const own = setBiasAmount(NO_BIAS, "vo2max", -1);
    expect(leaningOn(own, "vo2max")).toEqual(own);
    expect(leaningOn(NO_BIAS, "strength")).toEqual(NO_BIAS);
  });

  it("trainMyLimiterEndsWithItsBlockAndSaysSo", () => {
    const now = fromMs(1_767_000_000_000);
    const end = at(now, 14 * 86_400);
    let rider: AthleteProfile = { ...sam, trainsLimiter: true, limiterFocus: "vo2max", limiterUntil: end };
    expect(limiterOn(rider, now)).toBe("vo2max");
    expect(limiterOn(rider, end)).toBeUndefined();
    const early = endLimiterIfBlockOver(rider, now);
    expect(early.ended).toBe(false);
    rider = early.profile;
    const ended = endLimiterIfBlockOver(rider, end);
    expect(ended.ended).toBe(true);
    rider = ended.profile;
    expect(rider.trainsLimiter).toBeUndefined();
    expect(rider.limiterFocus).toBeUndefined();
    expect(rider.limiterEnded).toBe(true);
    const { limiterUntil: _, ...open } = rider;
    const kept = { ...open, trainsLimiter: true, limiterFocus: "vo2max" as const };
    expect(limiterOn(kept, at(end, 365 * 86_400))).toBe("vo2max");
  });
});

describe("durability work", () => {
  const rider = (weightKg: number, ftp?: number): AthleteProfile =>
    athlete({ weightKg, ...(ftp !== undefined ? { ftpOverride: ftp } : {}), availability: { ...athlete().availability, "6": 240 } });
  const work = (p: AthleteProfile) => priorWork(durabilityTemplate(ctx, p, 240)!, p.ftpOverride ?? 3 * p.weightKg, p.weightKg);

  it("priorWorkIsSetPerRiderInsideTenToFifteenKJPerKg", () => {
    const riders = [rider(85, 200), rider(72, 250), rider(62, 290), rider(70)];
    for (const r of riders) {
      const kj = work(r);
      expect(kj).toBeGreaterThanOrEqual(DURABILITY_TARGET[0]);
      expect(kj).toBeLessThanOrEqual(DURABILITY_TARGET[1]);
    }
    const weak = durabilityTemplate(ctx, riders[0]!, 240)!;
    const strong = durabilityTemplate(ctx, riders[2]!, 240)!;
    expect(durationMinutes(weak)).toBeGreaterThan(durationMinutes(strong));
    expect(weak.test).toBe("aerobicDurability");
    expect(strong.test).toBe("aerobicDurability");
  });

  it("theWeekPlansTheRidersLength", () => {
    const r = rider(62, 290);
    const week = planWeek(ctx, fromMs(1_780_000_000_000), pos(4, 3, "build"), 500, r, { test: "aerobicDurability" });
    const expected = durabilityTemplate(ctx, r, 240)!;
    expect(week.sessions.some((s) => templateIdOf(s.kind) === expected.id)).toBe(true);
  });
});
