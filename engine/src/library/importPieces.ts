// What a workout file reader hands back, and how its steps are written as notation (WorkoutImport.swift's Piece).
import type { WorkoutCue, WorkoutStep } from "../core/models";
import { int, round, trimWhitespace } from "../core/swift";
import { isRamp, target } from "./notation";

/** A step, or steps repeated, as files nest them. */
export type Piece = { step: WorkoutStep } | { repeated: [number, Piece[]] };

export interface Parsed {
  name?: string;
  description?: string;
  pieces: Piece[];
  notes: string[];
  adjustedOpenSteps: boolean;
}

export const emptyParsed = (name?: string, description?: string): Parsed => {
  const parsed: Parsed = { pieces: [], notes: [], adjustedOpenSteps: false };
  if (name !== undefined) parsed.name = name;
  if (description !== undefined) parsed.description = description;
  return parsed;
};

/** Shares of FTP are kept to the whole percent the notation writes. */
export const wholePercent = (x: number): number => round(x * 100) / 100;

/** Expected effort of an all-out step by its length, as the catalog writes them. */
export function allOutEffort(seconds: number): number {
  if (seconds <= 15) return 2.0;
  if (seconds <= 30) return 1.7;
  if (seconds <= 60) return 1.5;
  if (seconds <= 180) return 1.3;
  if (seconds <= 300) return 1.2;
  return 1.1;
}

/** Expected effort of a free ride where the file gives none (the builder's default). */
export const FREE_RIDE_EFFORT = 0.6;

/** The highest target a warm-up or cool-down ramp reaches; the catalog's stop at 75%. */
export const EASY_RAMP_TOP = 0.8;

export function pieceDuration(piece: Piece): number {
  if ("step" in piece) return piece.step.durationSec;
  let sum = 0;
  for (const p of piece.repeated[1]) sum += pieceDuration(p);
  return piece.repeated[0] * sum;
}

export function stepEquals(a: WorkoutStep, b: WorkoutStep): boolean {
  return (
    a.kind === b.kind &&
    a.durationSec === b.durationSec &&
    a.powerLow === b.powerLow &&
    a.powerHigh === b.powerHigh &&
    a.cadence === b.cadence &&
    a.allOut === b.allOut &&
    a.freeRide === b.freeRide &&
    a.maxSustainable === b.maxSustainable &&
    a.cues.length === b.cues.length &&
    a.cues.every((c, k) => c.offsetSec === b.cues[k]!.offsetSec && c.text === b.cues[k]!.text)
  );
}

/** Drops empty steps and repeats, and unwraps a repeat done once. */
export function prune(pieces: readonly Piece[]): Piece[] {
  return pieces.flatMap((piece): Piece[] => {
    if ("step" in piece) return piece.step.durationSec > 0 ? [piece] : [];
    const [count, inner] = piece.repeated;
    const kept = prune(inner);
    if (count <= 0 || kept.length === 0) return [];
    return count === 1 ? kept : [{ repeated: [count, kept] }];
  });
}

/** A ramp opening the workout up to an easy target is its warm-up, one closing it down from one its cool-down. */
export function placeRamps(input: readonly Piece[]): Piece[] {
  const pieces = [...input];
  const first = pieces[0];
  if (first && "step" in first) {
    const s = first.step;
    if (s.kind === "ramp" && s.powerHigh >= s.powerLow && s.powerHigh <= EASY_RAMP_TOP) pieces[0] = { step: { ...s, kind: "warmup" } };
  }
  const last = pieces[pieces.length - 1];
  if (last && "step" in last) {
    const s = last.step;
    if (s.kind === "ramp" && s.powerLow > s.powerHigh && s.powerLow <= EASY_RAMP_TOP) {
      pieces[pieces.length - 1] = { step: { ...s, kind: "cooldown" } };
    }
  }
  return pieces;
}

/** Folds runs of two to four steps that repeat back to back into `Nx(…)`. */
export function foldRepeats(steps: readonly WorkoutStep[]): Piece[] {
  const pieces: Piece[] = [];
  let index = 0;
  const same = (from: number, pattern: number, length: number) => {
    for (let k = 0; k < length; k++) if (!stepEquals(steps[from + k]!, steps[pattern + k]!)) return false;
    return true;
  };
  while (index < steps.length) {
    let best = { length: 0, count: 1 };
    for (let length = 2; length <= 4; length++) {
      if (!(index + 2 * length <= steps.length)) continue;
      // Sets are written work first, so a run that starts easier than it ends is the tail of one rep and the next.
      if (!(target(steps[index]!) >= target(steps[index + length - 1]!))) continue;
      let count = 1;
      while (index + (count + 1) * length <= steps.length && same(index + count * length, index, length)) count += 1;
      if (count >= 2 && count * length > best.length * best.count) best = { length, count };
    }
    if (best.count >= 2) {
      pieces.push({ repeated: [best.count, steps.slice(index, index + best.length).map((step) => ({ step }))] });
      index += best.length * best.count;
    } else {
      pieces.push({ step: steps[index]! });
      index += 1;
    }
  }
  return pieces;
}

export function piecesNotation(pieces: readonly Piece[]): string {
  return pieces.map(token).join(" ");
}

function percent(fraction: number): string {
  return `${Math.max(0, int(round(fraction * 100)))}`;
}

const NEWLINES = /[\n\r\u000B\u000C\u0085\u2028\u2029]/;

/** Braces end a cue in the notation, so they're dropped; a leading `30s:` would read as an offset. */
function cueToken(cue: WorkoutCue): string {
  const filtered = [...cue.text].filter((c) => c !== "{" && c !== "}").join("");
  const pieces: string[] = [];
  let current = "";
  for (const c of filtered) {
    if (NEWLINES.test(c)) {
      if (current !== "") pieces.push(current);
      current = "";
    } else current += c;
  }
  if (current !== "") pieces.push(current);
  const text = trimWhitespace(pieces.join(" "));
  if (text === "") return "";
  const guarded = cue.offsetSec === 0 && /^\p{Nd}+s:/u.test(text) ? `0s:${text}` : text;
  return cue.offsetSec > 0 ? `{${cue.offsetSec}s:${text}}` : `{${guarded}}`;
}

function token(piece: Piece): string {
  if ("repeated" in piece) return `${piece.repeated[0]}x(${piece.repeated[1].map(token).join(", ")})`;
  const step = piece.step;
  const duration = step.durationSec % 60 === 0 ? `${step.durationSec / 60}` : `${step.durationSec}s`;
  const cadence = step.cadence !== undefined ? `r${step.cadence}` : "";
  let body: string;
  if (isRamp(step)) {
    const prefix = step.kind === "cooldown" ? "cd" : step.kind === "ramp" ? "ramp" : "wu";
    body = `${prefix}${duration}@${percent(step.powerLow)}-${percent(step.powerHigh)}`;
  } else if (step.freeRide) {
    body = `${duration}@~${percent(target(step))}${cadence}`;
  } else if (step.allOut) {
    body = `${duration}@!${percent(target(step))}${cadence}`;
  } else {
    const low = percent(step.powerLow);
    const high = percent(step.powerHigh);
    body = `${duration}@${low === high ? low : `${low}-${high}`}${cadence}`;
  }
  return body + step.cues.map(cueToken).join("");
}
