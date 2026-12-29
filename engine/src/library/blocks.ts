// The workout builder's blocks, which write themselves as notation and read back from it (WorkoutBlock.swift).
import type { WorkoutStep } from "../core/models";
import { idiv, maxOf, parseInt10, round, trimWhitespaceAndNewlines } from "../core/swift";
import { isRamp, parseNotation, splitTopLevel, target, tokenize } from "./notation";

export type BlockKind = "warmup" | "steady" | "intervals" | "set" | "ramp" | "freeRide" | "cooldown";
export const BLOCK_KINDS: readonly BlockKind[] = ["warmup", "steady", "intervals", "set", "ramp", "freeRide", "cooldown"];

export interface BlockStep {
  durationSec: number;
  power: number;
  cadence?: number;
  allOut: boolean;
  cue: string;
}

export interface WorkoutBlock {
  kind: BlockKind;
  /** The block's length; for intervals, one on-rep. */
  durationSec: number;
  power: number;
  powerEnd: number;
  cadence?: number;
  allOut: boolean;
  repeats: number;
  offDurationSec: number;
  offPower: number;
  offCadence?: number;
  cue: string;
  steps: BlockStep[];
}

export function makeBlock(
  b: Pick<WorkoutBlock, "kind" | "durationSec" | "power"> & Partial<WorkoutBlock>,
): WorkoutBlock {
  const block: WorkoutBlock = {
    kind: b.kind,
    durationSec: b.durationSec,
    power: b.power,
    powerEnd: b.powerEnd ?? b.power,
    allOut: b.allOut ?? false,
    repeats: b.repeats ?? 1,
    offDurationSec: b.offDurationSec ?? 0,
    offPower: b.offPower ?? 0.5,
    cue: b.cue ?? "",
    steps: b.steps ?? [],
  };
  if (b.cadence !== undefined) block.cadence = b.cadence;
  if (b.offCadence !== undefined) block.offCadence = b.offCadence;
  return block;
}

const blockStep = (durationSec: number, power: number, extra: Partial<BlockStep> = {}): BlockStep => {
  const s: BlockStep = { durationSec, power, allOut: extra.allOut ?? false, cue: extra.cue ?? "" };
  if (extra.cadence !== undefined) s.cadence = extra.cadence;
  return s;
};

/** A new block with sensible defaults, as the builder adds it. */
export function newBlock(kind: BlockKind): WorkoutBlock {
  switch (kind) {
    case "warmup":
      return makeBlock({ kind, durationSec: 600, power: 0.45, powerEnd: 0.7 });
    case "steady":
      return makeBlock({ kind, durationSec: 600, power: 0.65 });
    case "intervals":
      return makeBlock({ kind, durationSec: 240, power: 1.05, repeats: 4, offDurationSec: 180, offPower: 0.5 });
    case "freeRide":
      return makeBlock({ kind, durationSec: 600, power: 0.6 });
    case "cooldown":
      return makeBlock({ kind, durationSec: 480, power: 0.65, powerEnd: 0.4 });
    case "ramp":
      return makeBlock({ kind, durationSec: 300, power: 0.7, powerEnd: 1.0 });
    case "set":
      return makeBlock({
        kind,
        durationSec: 0,
        power: 1.05,
        repeats: 3,
        steps: [blockStep(120, 0.95), blockStep(60, 1.05), blockStep(120, 0.95), blockStep(60, 1.05), blockStep(240, 0.5)],
      });
  }
}

export function blockTotalSec(block: WorkoutBlock): number {
  switch (block.kind) {
    case "intervals":
      return block.repeats * (block.durationSec + block.offDurationSec);
    case "set": {
      let s = 0;
      for (const step of block.steps) s += step.durationSec;
      return block.repeats * s;
    }
    default:
      return block.durationSec;
  }
}

/** The hardest target in the block, for its colour. */
export function blockPeakPower(block: WorkoutBlock): number {
  return block.kind === "set" ? (maxOf(block.steps.map((s) => s.power)) ?? block.power) : Math.max(block.power, block.powerEnd);
}

const duration = (seconds: number): string => (seconds % 60 === 0 ? `${idiv(seconds, 60)}` : `${seconds}s`);
const percent = (fraction: number): string => `${round(fraction * 100)}`;
const cadenceText = (rpm: number | undefined): string => (rpm === undefined ? "" : `r${rpm}`);
const stepText = (seconds: number, power: number, cadence: number | undefined, allOut: boolean): string =>
  `${duration(seconds)}@${allOut ? "!" : ""}${percent(power)}${cadenceText(cadence)}`;

/** Braces end a cue in the notation, so they're dropped from the text. */
function cueNotation(text: string): string {
  const clean = trimWhitespaceAndNewlines([...text].filter((c) => c !== "{" && c !== "}").join(""));
  return clean === "" ? "" : `{${clean}}`;
}

export function blockNotation(block: WorkoutBlock): string {
  const cue = cueNotation(block.cue);
  switch (block.kind) {
    case "warmup":
      return `wu${duration(block.durationSec)}@${percent(block.power)}-${percent(block.powerEnd)}${cue}`;
    case "cooldown":
      return `cd${duration(block.durationSec)}@${percent(block.power)}-${percent(block.powerEnd)}${cue}`;
    case "ramp":
      return `ramp${duration(block.durationSec)}@${percent(block.power)}-${percent(block.powerEnd)}${cue}`;
    case "set": {
      const parts = block.steps.map((s) => stepText(s.durationSec, s.power, s.cadence, s.allOut) + cueNotation(s.cue));
      return block.repeats > 1 ? `${block.repeats}x(${parts.join(", ")})` : parts.join(" ");
    }
    case "freeRide":
      return `${duration(block.durationSec)}@~${percent(block.power)}${cadenceText(block.cadence)}${cue}`;
    case "steady":
      return stepText(block.durationSec, block.power, block.cadence, block.allOut) + cue;
    case "intervals": {
      const on = stepText(block.durationSec, block.power, block.cadence, block.allOut) + cue;
      const pair = block.offDurationSec > 0 ? [on, stepText(block.offDurationSec, block.offPower, block.offCadence, false)] : [on];
      return block.repeats > 1 ? `${block.repeats}x(${pair.join(", ")})` : pair.join(" ");
    }
  }
}

export function blocksNotation(blocks: readonly WorkoutBlock[]): string {
  return blocks.map(blockNotation).join(" ");
}

export function blockFromStep(step: WorkoutStep): WorkoutBlock {
  const cue = step.cues[0]?.text ?? "";
  switch (step.kind) {
    case "warmup":
    case "cooldown":
    case "ramp":
      return makeBlock({ kind: step.kind, durationSec: step.durationSec, power: step.powerLow, powerEnd: step.powerHigh, cue });
    default:
      return makeBlock({
        kind: step.freeRide ? "freeRide" : "steady",
        durationSec: step.durationSec,
        power: target(step),
        cadence: step.cadence,
        allOut: step.allOut,
        cue,
      });
  }
}

/** Reads notation back into blocks: an `Nx(on, off)` pair is one intervals block, a repeat of three or more steps a set. */
export function blocksFromNotation(notation: string): WorkoutBlock[] {
  return tokenize(notation).flatMap((token): WorkoutBlock[] => {
    const steps = parseNotation(token);
    const open = token.indexOf("(");
    const repeats = open >= 0 && token.endsWith(")") ? parseInt10(token.slice(0, open).slice(0, -1)) : null;
    if (open < 0 || !token.endsWith(")") || repeats === null) return steps.map(blockFromStep);
    const parts = splitTopLevel(token.slice(open + 1, -1));
    const perRep = Math.trunc(steps.length / repeats);
    if (perRep !== parts.length || !steps.every((s) => !isRamp(s) && !s.freeRide)) return steps.map(blockFromStep);
    const rep = steps.slice(0, perRep);
    if (perRep >= 3) {
      return [
        makeBlock({
          kind: "set",
          durationSec: 0,
          power: maxOf(rep.map(target)) ?? 1,
          repeats,
          steps: rep.map((s) => blockStep(s.durationSec, target(s), { cadence: s.cadence, allOut: s.allOut, cue: s.cues[0]?.text ?? "" })),
        }),
      ];
    }
    const first = rep[0]!;
    const off = perRep === 2 ? rep[1] : undefined;
    if (off?.allOut === true) return steps.map(blockFromStep);
    return [
      makeBlock({
        kind: "intervals",
        durationSec: first.durationSec,
        power: target(first),
        cadence: first.cadence,
        allOut: first.allOut,
        repeats,
        offDurationSec: off?.durationSec ?? 0,
        offPower: off ? target(off) : 0.5,
        offCadence: off?.cadence,
        cue: first.cues[0]?.text ?? "",
      }),
    ];
  });
}
