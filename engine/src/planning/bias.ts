// The rider's nudges on their plan (TrainingBias.swift): which focus, how much more or less, how much harder or easier.
import type { Instant } from "../core/calendar";
import type { EngineContext } from "../core/context";
import type { NudgeFocus, TrainingBias, WorkoutCategory, ZoneNudge } from "../core/models";

export const NUDGE_FOCUSES: readonly NudgeFocus[] = ["endurance", "threshold", "vo2max", "anaerobic", "strength"];

export const NUDGE_TITLES: Record<NudgeFocus, string> = {
  endurance: "Endurance volume",
  threshold: "Threshold and sweet spot",
  vo2max: "VO2max",
  anaerobic: "Anaerobic and sprints",
  strength: "Strength",
};

/** A title mid-sentence: lowercase, VO2max kept as written. */
export function nudgePhrase(text: string): string {
  return text.toLowerCase().replaceAll("vo2max", "VO2max");
}

export const focusPhrase = (focus: NudgeFocus): string => nudgePhrase(NUDGE_TITLES[focus]);

/** The quality-session categories a focus weighs. */
export function focusCategories(focus: NudgeFocus): WorkoutCategory[] {
  switch (focus) {
    case "threshold":
      return ["sweetSpot", "threshold"];
    case "vo2max":
      return ["vo2max"];
    case "anaerobic":
      return ["anaerobic", "sprint"];
    default:
      return [];
  }
}

export const focusHasIntensity = (focus: NudgeFocus): boolean => focusCategories(focus).length > 0;

/** Strength only goes up one: two sessions a week in base is already the most the planner fits. */
export const amountRange = (focus: NudgeFocus): [number, number] => (focus === "strength" ? [-2, 1] : [-2, 2]);

export const BIAS_RANGE: [number, number] = [-2, 2];

export function focusOf(category: WorkoutCategory): NudgeFocus | undefined {
  return NUDGE_FOCUSES.find((f) => focusCategories(f).includes(category));
}

export function amountLabel(focus: NudgeFocus, step: number): string {
  if (step <= -2) return focus === "strength" ? "None" : "Much less";
  if (step === -1) return "Less";
  if (step === 0) return "As planned";
  if (step === 1) return "More";
  return "Much more";
}

export function intensityLabel(step: number): string {
  if (step <= -2) return "Much easier";
  if (step === -1) return "Easier";
  if (step === 0) return "As planned";
  if (step === 1) return "Harder";
  return "Much harder";
}

const isNeutralNudge = (n: ZoneNudge): boolean => n.amount === 0 && n.intensity === 0;

/** `TrainingBias(nudges:)`: neutral nudges drop out. */
export function makeBias(nudges: Partial<Record<NudgeFocus, ZoneNudge>> = {}): TrainingBias {
  const kept: Partial<Record<NudgeFocus, ZoneNudge>> = {};
  for (const f of NUDGE_FOCUSES) {
    const n = nudges[f];
    if (n && !isNeutralNudge(n)) kept[f] = { ...n };
  }
  return { nudges: kept };
}

export const NO_BIAS: TrainingBias = { nudges: {} };

export const biasAmount = (bias: TrainingBias, focus: NudgeFocus): number => bias.nudges[focus]?.amount ?? 0;
export const biasIntensity = (bias: TrainingBias, focus: NudgeFocus): number =>
  focusHasIntensity(focus) ? (bias.nudges[focus]?.intensity ?? 0) : 0;
export const biasIsNeutral = (bias: TrainingBias): boolean =>
  NUDGE_FOCUSES.every((f) => !bias.nudges[f] || isNeutralNudge(bias.nudges[f]!));

const clamp = (x: number, [lo, hi]: [number, number]) => Math.min(Math.max(x, lo), hi);

function updated(bias: TrainingBias, focus: NudgeFocus, change: (n: ZoneNudge) => void): TrainingBias {
  // Swift takes `nudges.values.first?.until`; nudges share one end (setUntil), so the first focus's is theirs.
  const first = NUDGE_FOCUSES.map((f) => bias.nudges[f]).find((n) => n !== undefined);
  const nudge: ZoneNudge = bias.nudges[focus] ? { ...bias.nudges[focus]! } : { amount: 0, intensity: 0 };
  if (!bias.nudges[focus] && first?.until !== undefined) nudge.until = first.until;
  change(nudge);
  const nudges = { ...bias.nudges };
  if (isNeutralNudge(nudge)) delete nudges[focus];
  else nudges[focus] = nudge;
  return { nudges };
}

export function setBiasAmount(bias: TrainingBias, focus: NudgeFocus, step: number): TrainingBias {
  return updated(bias, focus, (n) => {
    n.amount = clamp(step, amountRange(focus));
  });
}

export function setBiasIntensity(bias: TrainingBias, focus: NudgeFocus, step: number): TrainingBias {
  if (!focusHasIntensity(focus)) return bias;
  return updated(bias, focus, (n) => {
    n.intensity = clamp(step, BIAS_RANGE);
  });
}

/** Gives every nudge the same end: a date, or undefined for until changed. */
export function setBiasUntil(bias: TrainingBias, until: Instant | undefined): TrainingBias {
  const nudges: Partial<Record<NudgeFocus, ZoneNudge>> = {};
  for (const f of NUDGE_FOCUSES) {
    const n = bias.nudges[f];
    if (!n) continue;
    const copy = { ...n };
    if (until === undefined) delete copy.until;
    else copy.until = until;
    nudges[f] = copy;
  }
  return { nudges };
}

/** "Train my limiter" folded in: one step more of its focus, unless the rider set that focus's amount themselves. */
export function leaningOn(bias: TrainingBias, limiter: NudgeFocus | undefined): TrainingBias {
  if (limiter === undefined || !focusHasIntensity(limiter) || biasAmount(bias, limiter) !== 0) return bias;
  const nudge: ZoneNudge = { ...(bias.nudges[limiter] ?? { amount: 0, intensity: 0 }), amount: 1 };
  delete nudge.until;
  return { nudges: { ...bias.nudges, [limiter]: nudge } };
}

/** The nudges in one line: "More threshold and sweet spot, harder VO2max"; undefined with none. */
export function biasSummary(bias: TrainingBias): string | undefined {
  const parts: string[] = [];
  for (const focus of NUDGE_FOCUSES) {
    const amount = biasAmount(bias, focus);
    const hard = biasIntensity(bias, focus);
    const much = focus === "strength" && amount <= -2 ? "no" : amountLabel(focus, amount).toLowerCase();
    if (amount !== 0) parts.push(`${much} ${focusPhrase(focus)}`);
    if (hard !== 0) parts.push(`${intensityLabel(hard).toLowerCase()} ${focusPhrase(focus)}`);
  }
  if (parts.length === 0) return undefined;
  const line = parts.join(", ");
  return line.slice(0, 1).toUpperCase() + line.slice(1);
}

/** The nudges a week starting on `weekStart` plans with: expired ones drop out. */
export function activeBias(bias: TrainingBias, weekStart: Instant): TrainingBias {
  const nudges: Partial<Record<NudgeFocus, ZoneNudge>> = {};
  for (const f of NUDGE_FOCUSES) {
    const n = bias.nudges[f];
    if (n && (n.until === undefined || weekStart < n.until)) nudges[f] = n;
  }
  return makeBias(nudges);
}

/** The first day after the four-week block `today` is in: "for this block" ends there. */
export function blockEnd(ctx: EngineContext, anchor: Instant, today: Instant): Instant {
  const start = ctx.cal.startOfWeek(anchor);
  const weeks = Math.max(0, Math.trunc(ctx.cal.daysBetween(start, today) / 7));
  const blocks = Math.trunc(weeks / 4) + 1;
  return ctx.cal.addDays(start, blocks * 4 * 7);
}
