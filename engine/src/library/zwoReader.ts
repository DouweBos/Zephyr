// Zwift workout files (ZwoReader.swift): `<workout_file>` with a name, description and sport, and a `<workout>` of
// blocks whose powers are shares of FTP and durations seconds, read case-blind as Zwift does.
import type { StepKind, WorkoutCue, WorkoutStep } from "../core/models";
import { int, parseDouble, round } from "../core/swift";
import { allOutEffort, emptyParsed, foldRepeats, FREE_RIDE_EFFORT, type Parsed, type Piece, wholePercent } from "./importPieces";
import { makeStep } from "./notation";
import { WorkoutImportError } from "./workoutImport";
import { parseXML, XMLBroken, xmlChild, type XMLNode, xmlNumber } from "./xml";

const num = (node: XMLNode, a: string) => xmlNumber(node, a, parseDouble);
const seconds = (node: XMLNode, a: string) => {
  const v = num(node, a);
  return v === undefined ? undefined : int(round(v));
};

function power(node: XMLNode, single: string, low: string, high: string): [number, number] | undefined {
  const value = num(node, single);
  if (value !== undefined) return [value, value];
  const lower = num(node, low);
  const upper = num(node, high);
  if (lower === undefined || upper === undefined) return undefined;
  return [Math.min(lower, upper), Math.max(lower, upper)];
}

function cadence(node: XMLNode): number | undefined {
  const value = num(node, "cadence");
  if (value !== undefined) return int(round(value));
  const low = num(node, "cadencelow");
  const high = num(node, "cadencehigh");
  if (low === undefined || high === undefined) return undefined;
  return int(round((low + high) / 2));
}

/** Text events in [lower, upper), timed from `start`; also how many fell outside. */
function cues(node: XMLNode, lower: number, upper: number, start = 0): [WorkoutCue[], number] {
  const out: WorkoutCue[] = [];
  let outside = 0;
  for (const event of node.children) {
    if (event.name !== "textevent") continue;
    const offset = seconds(event, "timeoffset") ?? 0;
    const message = event.attributes.message ?? event.text;
    if (!(offset >= lower && offset < upper)) {
      outside += 1;
      continue;
    }
    out.push({ offsetSec: offset - start, text: message });
  }
  return [out, outside];
}

export function readZwo(text: string, fileName: string): Parsed {
  let root: XMLNode;
  try {
    root = parseXML(text);
  } catch (error) {
    if (!(error instanceof XMLBroken)) throw error;
    throw WorkoutImportError.unreadable(
      fileName,
      "zwo",
      error.line > 0 ? `its XML is broken at line ${error.line}` : "its XML is broken",
    );
  }
  if (root.name !== "workout_file") throw WorkoutImportError.unreadable(fileName, "zwo", "it has no <workout_file> at its root");
  const sport = xmlChild(root, "sporttype")?.text.toLowerCase();
  if (sport !== undefined && sport !== "" && sport !== "bike") {
    throw WorkoutImportError.notCycling(fileName, sport === "run" ? "running" : sport);
  }
  const workout = xmlChild(root, "workout");
  if (!workout) throw WorkoutImportError.unreadable(fileName, "zwo", "it has no <workout> section");
  const parsed = emptyParsed(xmlChild(root, "name")?.text, xmlChild(root, "description")?.text);
  let run: WorkoutStep[] = [];
  const flush = () => {
    parsed.pieces.push(...foldRepeats(run));
    run = [];
  };
  workout.children.forEach((block, index) => {
    const position = `Block ${index + 1}`;
    switch (block.name) {
      case "intervalst": {
        flush();
        const piece = intervals(block, position, parsed.notes);
        if (piece) parsed.pieces.push(piece);
        break;
      }
      case "warmup":
      case "cooldown":
      case "ramp":
      case "steadystate":
      case "solidstate":
      case "freeride":
      case "maxeffort": {
        const s = step(block, position, parsed.notes);
        if (s) run.push(s);
        break;
      }
      case "textevent":
        parsed.notes.push("A message outside any block wasn't kept.");
        break;
      default:
        parsed.notes.push(`${position} (<${block.original}>) isn't a block Zephyr knows, so it was skipped.`);
    }
  });
  flush();
  return parsed;
}

function step(block: XMLNode, position: string, notes: string[]): WorkoutStep | undefined {
  const duration = seconds(block, "duration");
  if (duration === undefined || !(duration > 0)) {
    notes.push(`${position} (<${block.original}>) has no duration, so it was skipped.`);
    return undefined;
  }
  const cad = cadence(block);
  let s: WorkoutStep;
  switch (block.name) {
    case "warmup":
    case "cooldown":
    case "ramp": {
      const low = num(block, "powerlow");
      const high = num(block, "powerhigh");
      if (low === undefined || high === undefined) {
        notes.push(`${position} (<${block.original}>) has no powers, so it was skipped.`);
        return undefined;
      }
      const kind: StepKind = block.name === "warmup" ? "warmup" : block.name === "cooldown" ? "cooldown" : "ramp";
      s = makeStep(kind, duration, wholePercent(low), wholePercent(high));
      if (cad !== undefined) notes.push(`${position}'s cadence wasn't kept: ramps carry no cadence in Zephyr.`);
      break;
    }
    case "freeride":
      s = makeStep("steady", duration, FREE_RIDE_EFFORT, FREE_RIDE_EFFORT, { cadence: cad, freeRide: true });
      break;
    case "maxeffort": {
      const effort = allOutEffort(duration);
      s = makeStep("steady", duration, effort, effort, { cadence: cad, allOut: true });
      break;
    }
    default: {
      const p = power(block, "power", "powerlow", "powerhigh");
      if (!p) {
        notes.push(`${position} (<${block.original}>) has no power, so it was skipped.`);
        return undefined;
      }
      s = makeStep("steady", duration, wholePercent(p[0]), wholePercent(p[1]), { cadence: cad });
    }
  }
  const [found, dropped] = cues(block, 0, duration);
  s.cues = found;
  if (dropped > 0) notes.push(`${position} had ${dropped} message${dropped === 1 ? "" : "s"} timed past its end, not kept.`);
  return s;
}

function intervals(block: XMLNode, position: string, notes: string[]): Piece | undefined {
  const on = seconds(block, "onduration");
  const onPower = power(block, "onpower", "poweronlow", "poweronhigh");
  if (on === undefined || !(on > 0) || !onPower) {
    notes.push(`${position} (<IntervalsT>) has no on duration or power, so it was skipped.`);
    return undefined;
  }
  const off = seconds(block, "offduration") ?? 0;
  const offPower = power(block, "offpower", "powerofflow", "poweroffhigh") ?? [0.5, 0.5];
  const repeats = Math.max(1, int(num(block, "repeat") ?? 1));
  const resting = num(block, "cadenceresting");
  const onStep = makeStep("steady", on, wholePercent(onPower[0]), wholePercent(onPower[1]), { cadence: cadence(block) });
  const offStep = makeStep("steady", off, wholePercent(offPower[0]), wholePercent(offPower[1]), {
    cadence: resting === undefined ? undefined : int(round(resting)),
  });
  // Messages are timed from the set's start: those in the first rep ride every rep, later ones can't be kept.
  const [onCues] = cues(block, 0, on);
  const [offCues] = cues(block, on, on + off, on);
  onStep.cues = onCues;
  offStep.cues = offCues;
  const later = block.children.filter((c) => c.name === "textevent").length - onCues.length - offCues.length;
  if (later > 0) {
    const verb = later === 1 ? "message after the first interval wasn't" : "messages after the first interval weren't";
    notes.push(`${position}'s ${later} ${verb} kept; the first interval's show every rep.`);
  }
  return { repeated: [repeats, [{ step: onStep }, { step: offStep }]] };
}
