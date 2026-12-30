// How the week planner applies the rider's nudges (spec/engine/zone-nudges.md), ported from NudgePlanner.swift and
// NudgedRotation.swift. Nudges choose which sessions and how hard within a category; never the load, count or spacing.
import type { AthleteProfile, RideVariant, TrainingBias, TrainingFocus, TrainingPhase, WorkoutCategory, WorkoutTemplate } from "../core/models";
import { CATEGORY_TITLES } from "../core/models";
import { sortedBy } from "../core/swift";
import { intensityFactor } from "../library/workout";
import {
  BIAS_RANGE,
  biasAmount,
  biasIntensity,
  focusCategories,
  focusHasIntensity,
  focusOf,
  focusPhrase,
  NUDGE_FOCUSES,
  nudgePhrase,
  setBiasAmount,
} from "./bias";
import { CYCLE_LENGTH, keyCategories, phasesForCycle, type TrainingStatus } from "./periodization";
import { PHASE_TITLES } from "./plan";

export const NUDGE_STEP_SHARE = 0.5;
export const LONG_RIDE_SHARE_STEP = 0.04;
export const QUALITY_MINUTES_STEP = 10;
export const LESS_TRAINED_VO2MAX_CAP = 1;

/** The bias the week plans with: "much more VO2max" capped at more for less-trained riders. */
export function cappedBias(bias: TrainingBias, status: TrainingStatus, notes: string[]): TrainingBias {
  if (!(status === "lessTrained" && biasAmount(bias, "vo2max") > LESS_TRAINED_VO2MAX_CAP)) return bias;
  notes.push("More VO2max, not much more, until your fitness is higher: newer riders do as well on a more mixed week.");
  return setBiasAmount(bias, "vo2max", LESS_TRAINED_VO2MAX_CAP);
}

export const KEPT_VO2MAX_NOTE = "Kept one VO2max session this block: a block keeps some of the hardest work.";

/** "VO2max to none" keeps one VO2max session in each block that had any: the un-nudged rotation's first slot of it. */
export function keptVO2maxSlot(
  bias: TrainingBias,
  cycle: number,
  focus: TrainingFocus,
  keyCount: (phase: TrainingPhase) => number,
): { week: number; slot: number } | undefined {
  if (!(biasAmount(bias, "vo2max") <= BIAS_RANGE[0])) return undefined;
  for (let week = 1; week <= CYCLE_LENGTH; week++) {
    const phase = phasesForCycle(cycle)[week - 1]!;
    const rotation = keyCategories(focus, phase);
    if (rotation.length === 0) continue;
    const seed = cycle * 7 + week;
    const count = keyCount(phase);
    for (let slot = 0; slot < count; slot++) {
      if (rotation[(seed + slot) % rotation.length] === "vo2max") return { week, slot };
    }
  }
  return undefined;
}

/** The phase's quality rotation reweighted by the nudges; never emptied, and two kinds stay two. */
export function nudgedRotation(
  base: WorkoutCategory[],
  bias: TrainingBias,
  phase: TrainingPhase,
  notes: string[],
): WorkoutCategory[] {
  const nudged = NUDGE_FOCUSES.filter((f) => focusHasIntensity(f) && biasAmount(bias, f) !== 0);
  if (nudged.length === 0 || base.length === 0) return base;
  const order: WorkoutCategory[] = [];
  const original = new Map<WorkoutCategory, number>();
  for (const category of base) {
    if (!original.has(category)) order.push(category);
    original.set(category, (original.get(category) ?? 0) + 2);
  }
  const weight = new Map(original);
  for (const focus of nudged) {
    const present = order.filter((c) => focusCategories(focus).includes(c));
    if (present.length === 0) {
      if (biasAmount(bias, focus) > 0) notes.push(absentNote(focus, phase));
      continue;
    }
    for (const category of present) {
      const occurrences = Math.trunc((original.get(category) ?? 0) / 2);
      weight.set(category, Math.max(0, (original.get(category) ?? 0) + biasAmount(bias, focus) * occurrences));
    }
  }
  const minimum = Math.min(2, order.length);
  for (;;) {
    if (order.filter((c) => (weight.get(c) ?? 0) > 0).length >= minimum) break;
    const empty = order.filter((c) => (weight.get(c) ?? 0) === 0);
    if (empty.length === 0) break;
    let restored = empty[0]!;
    for (const c of empty) if ((original.get(restored) ?? 0) < (original.get(c) ?? 0)) restored = c;
    weight.set(restored, 1);
    notes.push(keptNote(restored, phase, order.length === 1));
  }
  return smoothRoundRobin(order, weight);
}

/** Spreads each category through the rotation in proportion to its weight, deterministically. */
export function smoothRoundRobin(order: WorkoutCategory[], weight: Map<WorkoutCategory, number>): WorkoutCategory[] {
  let total = 0;
  for (const c of order) total += weight.get(c) ?? 0;
  const current = new Map<WorkoutCategory, number>(order.map((c) => [c, 0]));
  const sequence: WorkoutCategory[] = [];
  for (let i = 0; i < total; i++) {
    for (const c of order) current.set(c, (current.get(c) ?? 0) + (weight.get(c) ?? 0));
    if (order.length === 0) break;
    let next = order[0]!;
    for (const c of order) if ((current.get(next) ?? 0) < (current.get(c) ?? 0)) next = c;
    current.set(next, (current.get(next) ?? 0) - total);
    sequence.push(next);
  }
  return sequence;
}

/** The harder or easier step a quality session of `category` is picked with. Recovery weeks never go harder. */
export function nudgeIntensity(category: WorkoutCategory, bias: TrainingBias, phase: TrainingPhase, notes: string[]): number {
  const focus = focusOf(category);
  if (focus === undefined) return 0;
  const step = biasIntensity(bias, focus);
  if (phase === "recovery" && step > 0) {
    notes.push(`Recovery week stays easy: harder ${focusPhrase(focus)} picks up next week.`);
    return 0;
  }
  return step;
}

/** The share of candidates a harder or easier step keeps: half at one step, a third at two. */
export function narrowed(pool: WorkoutTemplate[], intensity: number, variant: RideVariant): WorkoutTemplate[] {
  if (intensity === 0 || pool.length <= 1) return pool;
  const sorted = sortedBy(pool, (a, b) => {
    const fa = intensityFactor(a, variant);
    const fb = intensityFactor(b, variant);
    return fa !== fb ? fa < fb : a.id < b.id;
  });
  const keep = Math.max(1, Math.trunc(Math.ceil(pool.length / (Math.abs(intensity) >= 2 ? 3 : 2))));
  return intensity > 0 ? sorted.slice(sorted.length - keep) : sorted.slice(0, keep);
}

/** The long ride's share of the week's load. Recovery weeks keep theirs. */
export function longRideShare(share: number, bias: TrainingBias, phase: TrainingPhase, notes: string[]): number {
  const step = biasAmount(bias, "endurance");
  if (step === 0) return share;
  if (phase === "recovery") {
    if (step > 0) notes.push("Recovery week keeps its shorter long ride.");
    return share;
  }
  return share + step * LONG_RIDE_SHARE_STEP;
}

/** A quality session's aim: more endurance trims it, never below 45 minutes. */
export function nudgedQualityMinutes(minutes: number, bias: TrainingBias): number {
  const step = biasAmount(bias, "endurance");
  if (step <= 0) return minutes;
  return Math.max(45, minutes - step * QUALITY_MINUTES_STEP);
}

/** Strength sessions this week: fewer on request, one more only in base and only up to two. */
export function nudgedStrengthCount(
  count: number,
  bias: TrainingBias,
  phase: TrainingPhase,
  profile: AthleteProfile,
  notes: string[],
): number {
  const step = biasAmount(bias, "strength");
  if (step < 0) return Math.max(0, count + step);
  if (step <= 0) return count;
  if (profile.strengthPerWeek <= 0) return count;
  if (phase !== "base") {
    notes.push(`${PHASE_TITLES[phase]} weeks keep one strength session: enough to hold what base built.`);
    return count;
  }
  if (count >= 2) {
    notes.push("Two strength sessions is the most a base week fits.");
    return count;
  }
  return count + step;
}

export function absentNote(focus: Parameters<typeof focusPhrase>[0], phase: TrainingPhase): string {
  switch (phase) {
    case "base":
      return `No ${focusPhrase(focus)} in base weeks: more starts with build.`;
    case "build":
      return `No ${focusPhrase(focus)} in this build for your focus.`;
    case "recovery":
      return "Recovery week keeps its one short session.";
  }
}

export function keptNote(category: WorkoutCategory, phase: TrainingPhase, single: boolean): string {
  const name = nudgePhrase(CATEGORY_TITLES[category]);
  return single
    ? `Kept one ${name} session: ${phase === "recovery" ? "recovery weeks keep one short quality session" : "it's this phase's only kind"}.`
    : `Kept some ${name}: a block mixes at least two kinds of hard session.`;
}

/** A slot keeps its un-nudged kind unless the nudge moves it: more of a kind never plans fewer of it in a week. */
export class NudgedRotation {
  readonly release = new Map<WorkoutCategory, number>();
  readonly gains: { category: WorkoutCategory; upTo: number }[] = [];

  constructor(
    readonly base: WorkoutCategory[],
    nudged: WorkoutCategory[],
  ) {
    const shares = (rotation: WorkoutCategory[]) => {
      const out = new Map<WorkoutCategory, number>();
      for (const c of rotation) out.set(c, (out.get(c) ?? 0) + 1 / rotation.length);
      return out;
    };
    const before = shares(base);
    const after = nudged.length === 0 ? before : shares(nudged);
    for (const [category, share] of before) {
      this.release.set(category, Math.max(0, (share - (after.get(category) ?? 0)) / share));
    }
    const seen = new Set<WorkoutCategory>();
    const grown: [WorkoutCategory, number][] = [];
    for (const category of base) {
      if (seen.has(category)) continue;
      seen.add(category);
      const gain = (after.get(category) ?? 0) - (before.get(category) ?? 0);
      if (gain > 1e-9) grown.push([category, gain]);
    }
    let total = 0;
    for (const [, g] of grown) total += g;
    let running = 0;
    for (const [category, gain] of grown) {
      running += gain / total;
      this.gains.push({ category, upTo: running });
    }
  }

  /** The kind of the rotation's `slot`; which turns move follows a golden-ratio sequence over `turn`. */
  category(slot: number, turn: number): WorkoutCategory {
    const kind = this.base[Math.abs(slot) % this.base.length]!;
    const share = this.release.get(kind) ?? 0;
    const u = (Math.abs(turn) * 0.618_033_988_749_895) % 1;
    if (!(share > 0) || !(u < share) || this.gains.length === 0) return kind;
    const pick = u / share;
    return this.gains.find((g) => pick < g.upTo)?.category ?? this.gains[this.gains.length - 1]!.category;
  }
}
