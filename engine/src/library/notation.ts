// The compact text the library is written in (spec/engine/workout-library.md), ported from WorkoutNotation.swift.
//
//     wu10 3x(12@88-93, 5@55) e20@65 cd8
import type { WorkoutCue, WorkoutStep } from "../core/models";
import { int, parseDouble, parseInt10, split, trimWhitespace } from "../core/swift";

export class NotationError extends Error {
  constructor(
    readonly kind: "badToken" | "unbalanced",
    readonly token?: string,
  ) {
    super(kind === "badToken" ? `Bad token ${token}` : "Unbalanced");
  }
}

export function makeStep(
  kind: WorkoutStep["kind"],
  durationSec: number,
  powerLow: number,
  powerHigh: number = powerLow,
  extra: Partial<Pick<WorkoutStep, "cadence" | "allOut" | "freeRide" | "maxSustainable" | "cues">> = {},
): WorkoutStep {
  const step: WorkoutStep = {
    kind,
    durationSec,
    powerLow,
    powerHigh,
    allOut: extra.allOut ?? false,
    freeRide: extra.freeRide ?? false,
    maxSustainable: extra.maxSustainable ?? false,
    cues: extra.cues ?? [],
  };
  if (extra.cadence !== undefined) step.cadence = extra.cadence;
  return step;
}

/** The ERG target: the middle of the range. */
export const target = (step: WorkoutStep): number => (step.powerLow + step.powerHigh) / 2;
export const isRamp = (step: WorkoutStep): boolean =>
  step.kind === "warmup" || step.kind === "cooldown" || step.kind === "ramp";
export const isWarmupOrCooldown = (step: WorkoutStep): boolean => step.kind === "warmup" || step.kind === "cooldown";
export const releasesTrainer = (step: WorkoutStep): boolean => step.allOut || step.freeRide || step.maxSustainable;

export function parseNotation(text: string): WorkoutStep[] {
  const steps: WorkoutStep[] = [];
  for (const token of tokenize(text)) steps.push(...parseToken(token));
  return classify(steps);
}

/** Splits on spaces, keeping `Nx(…)` groups (which contain spaces and commas) whole. */
export function tokenize(text: string): string[] {
  const tokens: string[] = [];
  let current = "";
  let depth = 0;
  let inCue = false;
  for (const char of text) {
    if (char === "{") inCue = true;
    if (char === "}") inCue = false;
    if (!inCue && char === "(") depth += 1;
    if (!inCue && char === ")") depth -= 1;
    if (char === " " && depth === 0 && !inCue) {
      if (current !== "") tokens.push(current);
      current = "";
    } else {
      current += char;
    }
  }
  if (current !== "") tokens.push(current);
  return tokens;
}

/** Splits on commas outside parentheses, so `2x(3x(…), 5@55)` keeps its inner group. */
export function splitTopLevel(text: string): string[] {
  const parts: string[] = [];
  let current = "";
  let depth = 0;
  let inCue = false;
  for (const char of text) {
    if (char === "{") inCue = true;
    if (char === "}") inCue = false;
    if (!inCue && char === "(") depth += 1;
    if (!inCue && char === ")") depth -= 1;
    if (char === "," && depth === 0 && !inCue) {
      parts.push(current);
      current = "";
    } else {
      current += char;
    }
  }
  parts.push(current);
  return parts;
}

function parseToken(token: string): WorkoutStep[] {
  const open = token.indexOf("(");
  if (!token.endsWith("}") && open >= 0 && token.endsWith(")")) {
    const head = token.slice(0, open);
    const count = head.endsWith("x") ? parseInt10(head.slice(0, -1)) : null;
    if (count === null || count <= 0) throw new NotationError("badToken", token);
    const inner = token.slice(open + 1, -1);
    const block = splitTopLevel(inner)
      .map(trimWhitespace)
      .flatMap((part) => parseToken(part));
    const out: WorkoutStep[] = [];
    for (let i = 0; i < count; i++) for (const step of block) out.push({ ...step, cues: step.cues.map((c) => ({ ...c })) });
    return out;
  }
  const [body, cues] = splitCues(token);
  if (body.includes("(") || body.includes(")")) throw new NotationError("unbalanced");
  const step = parseStep(body, token);
  step.cues = cues;
  return [step];
}

function bounds(text: string): number[] {
  return split(text, "-")
    .map(parseDouble)
    .filter((v): v is number => v !== null);
}

function parseStep(body: string, token: string): WorkoutStep {
  if (body.startsWith("ramp")) {
    const parts = split(body.slice(4), "@", 1);
    const b = parts.length === 2 ? bounds(parts[1]!) : [];
    if (parts.length === 0 || b.length !== 2) throw new NotationError("badToken", token);
    const duration = parseDuration(parts[0]!, token);
    if (duration <= 0) throw new NotationError("badToken", token);
    return makeStep("ramp", duration, b[0]! / 100, b[1]! / 100);
  }
  for (const [prefix, kind, low, high] of [
    ["wu", "warmup", 0.45, 0.7],
    ["cd", "cooldown", 0.65, 0.4],
  ] as const) {
    if (!body.startsWith(prefix)) continue;
    const parts = split(body.slice(2), "@", 1);
    if (parts.length === 0) throw new NotationError("badToken", token);
    const duration = parseDuration(parts[0]!, token);
    if (parts.length !== 2) return makeStep(kind, duration, low, high);
    const b = bounds(parts[1]!);
    if (b.length !== 2) throw new NotationError("badToken", token);
    return makeStep(kind, duration, b[0]! / 100, b[1]! / 100);
  }
  return parseSteady(body, token);
}

/** Peels trailing `{…}` cues off a step; `{30s:…}` places one 30 s into the step. */
function splitCues(token: string): [string, WorkoutCue[]] {
  let body = token;
  const cues: WorkoutCue[] = [];
  while (body.endsWith("}")) {
    const open = body.lastIndexOf("{");
    if (open < 0) throw new NotationError("unbalanced");
    let text = body.slice(open + 1, -1);
    body = body.slice(0, open);
    let offset = 0;
    const colon = text.indexOf(":");
    if (colon >= 0) {
      const head = text.slice(0, colon);
      const seconds = head.endsWith("s") ? parseInt10(head.slice(0, -1)) : null;
      if (seconds !== null) {
        offset = seconds;
        text = text.slice(colon + 1);
      }
    }
    cues.unshift({ offsetSec: offset, text });
  }
  if (body.includes("{") || body.includes("}")) throw new NotationError("unbalanced");
  return [body, cues];
}

function parseSteady(body: string, token: string): WorkoutStep {
  const halves = split(body, "@", 1);
  if (halves.length !== 2) throw new NotationError("badToken", token);
  const duration = parseDuration(halves[0]!, token);
  let goal = halves[1]!;
  const allOut = goal.startsWith("!");
  const freeRide = goal.startsWith("~");
  if (allOut || freeRide) goal = [...goal].slice(1).join("");
  let cadence: number | undefined;
  const r = goal.indexOf("r");
  if (r >= 0) {
    cadence = parseInt10(goal.slice(r + 1)) ?? undefined;
    goal = goal.slice(0, r);
  }
  const b = bounds(goal);
  if (b.length !== 1 && b.length !== 2) throw new NotationError("badToken", token);
  if (duration <= 0) throw new NotationError("badToken", token);
  return makeStep("steady", duration, b[0]! / 100, b[b.length - 1]! / 100, { cadence, allOut, freeRide });
}

function parseDuration(text: string, token: string): number {
  if (text.endsWith("s")) {
    const seconds = parseInt10(text.slice(0, -1));
    if (seconds !== null) return seconds;
  }
  const minutes = parseDouble(text);
  if (minutes !== null && Number.isFinite(minutes)) return int(minutes * 60);
  throw new NotationError("badToken", token);
}

/** Hard blocks become intervals and the easy blocks between them recoveries, which is how players and devices show them. */
function classify(steps: WorkoutStep[]): WorkoutStep[] {
  const hasHard = steps.some((s) => target(s) >= 0.8 && s.kind === "steady" && !s.freeRide);
  return steps.map((step) => {
    if (step.kind !== "steady" || step.freeRide) return step;
    if (step.allOut || target(step) >= 1.0 || (target(step) >= 0.8 && step.durationSec <= 30 * 60)) {
      return { ...step, kind: "interval" };
    }
    if (hasHard && target(step) <= 0.6) return { ...step, kind: "recovery" };
    return step;
  });
}
