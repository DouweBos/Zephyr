// FIT workout files (FITWorkoutReader.swift): a `workout` message with the name, description and sport, and one
// `workout_step` per step. Power targets are a zone or a custom range in % of FTP or watts plus 1000; heart rate,
// cadence and open targets become free rides; repeat steps fold the steps since their start into `Nx(…)`.
import type { WorkoutStep } from "../core/models";
import { formatFixed, int, round } from "../core/swift";
import { HEART_RATE_ZONES } from "../metrics/zones";
import { decodeFIT, FITDecodeFailure, fitInt, type FITMessage, fitString } from "./fitDecoder";
import { emptyParsed, FREE_RIDE_EFFORT, type Parsed, type Piece, pieceDuration, wholePercent } from "./importPieces";
import { makeStep } from "./notation";
import { WorkoutImportError, type WorkoutImportContext } from "./workoutImport";

const GLOBAL = { fileID: 0, workout: 26, workoutStep: 27 };
const F = {
  name: 0,
  durationType: 1,
  durationValue: 2,
  targetType: 3,
  targetValue: 4,
  customLow: 5,
  customHigh: 6,
  intensity: 7,
  notes: 8,
  secondaryTargetType: 19,
  secondaryTargetValue: 20,
  secondaryCustomLow: 21,
  secondaryCustomHigh: 22,
  messageIndex: 254,
};

/** Coggan's bands for a power zone target ([Power zones]); zone 1 and 7 get a riding range. */
export const FIT_POWER_ZONES: Record<number, [number, number]> = {
  1: [0.45, 0.55],
  2: [0.56, 0.75],
  3: [0.76, 0.9],
  4: [0.91, 1.05],
  5: [1.06, 1.2],
  6: [1.21, 1.49],
  7: [1.5, 1.7],
};
/** Expected power for a heart-rate zone (Friel's five on threshold heart rate), ridden as a free ride. */
export const FIT_HEART_RATE_EFFORT: Record<number, number> = { 1: 0.5, 2: 0.65, 3: 0.8, 4: 0.92, 5: 1.02 };
const OPEN_WARMUP_SEC = 600;
const OPEN_STEP_SEC = 300;
/** Distance steps are timed at an indoor speed of 30 km/h. */
const ASSUMED_SPEED_MS = 30 / 3.6;

export function readFITWorkout(bytes: Uint8Array, fileName: string, context: WorkoutImportContext): Parsed {
  const messages = decode(bytes, fileName);
  const workout = messages.find((m) => m.global === GLOBAL.workout);
  // Sport 2 is cycling, 0 generic; anything else is another sport's workout.
  const sport = workout ? fitInt(workout, 4) : undefined;
  if (sport !== undefined && sport !== 0 && sport !== 2) throw WorkoutImportError.notCycling(fileName, sportName(sport));
  const parsed = emptyParsed(workout ? fitString(workout, 8) : undefined, workout ? fitString(workout, 17) : undefined);
  const steps = messages.filter((m) => m.global === GLOBAL.workoutStep);
  const built: { start: number; piece: Piece }[] = [];
  steps.forEach((message, order) => {
    const index = fitInt(message, F.messageIndex) ?? order;
    const durationType = fitInt(message, F.durationType) ?? 0;
    const label = `Step ${index + 1}`;
    if ((durationType >= 6 && durationType <= 13) || (durationType >= 17 && durationType <= 18)) {
      const from = fitInt(message, F.durationValue) ?? -1;
      let split = built.findIndex((b) => b.start >= from);
      if (split < 0) split = built.length;
      if (!(from >= 0 && from < index && split < built.length)) {
        parsed.notes.push(`${label} repeats steps that aren't there, so it was skipped.`);
        return;
      }
      const inner = built.slice(split).map((b) => b.piece);
      built.splice(split);
      const count = repeatCount(message, durationType, inner, label, parsed.notes);
      built.push({ start: from, piece: { repeated: [count, inner] } });
      return;
    }
    const s = step(message, label, context, parsed.notes);
    if (s) {
      built.push({ start: index, piece: { step: s } });
      if (givenOpenLength(message)) parsed.adjustedOpenSteps = true;
    }
  });
  parsed.pieces = built.map((b) => b.piece);
  return parsed;
}

function decode(bytes: Uint8Array, fileName: string): FITMessage[] {
  let messages: FITMessage[];
  try {
    messages = decodeFIT(bytes);
  } catch (error) {
    if (!(error instanceof FITDecodeFailure)) throw error;
    const reason = {
      notFIT: "it doesn't start like a FIT file",
      truncated: "it ends early",
      badChecksum: "it's damaged (its checksum doesn't match)",
      undefinedMessage: "a message has no definition",
    }[error.kind];
    throw WorkoutImportError.unreadable(fileName, "fit", reason);
  }
  const fileID = messages.find((m) => m.global === GLOBAL.fileID);
  if (!fileID || fitInt(fileID, 0) !== 5) throw WorkoutImportError.notAWorkout(fileName);
  return messages;
}

function repeatCount(message: FITMessage, type: number, inner: Piece[], label: string, notes: string[]): number {
  const value = fitInt(message, F.targetValue) ?? 1;
  let sum = 0;
  for (const p of inner) sum += pieceDuration(p);
  const block = Math.max(1, sum);
  switch (type) {
    case 6:
      return Math.max(1, value);
    case 7: {
      const count = Math.max(1, int(round(value / 1000 / block)));
      notes.push(`${label} repeats for ${minutes(Math.trunc(value / 1000))}: ${count} time${count === 1 ? "" : "s"} here.`);
      return count;
    }
    case 8: {
      const seconds = value / 100 / ASSUMED_SPEED_MS;
      const count = Math.max(1, int(round(seconds / block)));
      notes.push(`${label} repeats for a distance, timed at 30 km/h: ${count} time${count === 1 ? "" : "s"} here.`);
      return count;
    }
    default:
      notes.push(`${label} repeats until a heart-rate or power condition, which Zephyr can't watch for: ridden once here.`);
      return 1;
  }
}

function step(message: FITMessage, label: string, context: WorkoutImportContext, notes: string[]): WorkoutStep | undefined {
  const intensity = fitInt(message, F.intensity) ?? 0;
  const length = duration(message, intensity, label, notes);
  if (!(length > 0)) return undefined;
  const freeEffort =
    intensity === 1 || intensity === 4 ? 0.5 : intensity === 2 || intensity === 3 ? 0.55 : FREE_RIDE_EFFORT;
  let s = makeStep("steady", length, freeEffort, freeEffort, { freeRide: true });
  const cues = [fitString(message, F.name), fitString(message, F.notes)].filter((c): c is string => c !== undefined);
  const applied = applyTarget(message, s, label, context, notes);
  s = applied.step;
  if (applied.cue !== undefined) cues.push(applied.cue);
  if (fitInt(message, F.secondaryTargetType) === 3) {
    const c = cadence(fitInt(message, F.secondaryCustomLow), fitInt(message, F.secondaryCustomHigh));
    if (c === undefined) delete s.cadence;
    else s.cadence = c;
  }
  s.cues = cues.length === 0 ? [] : [{ offsetSec: 0, text: cues.join(". ") }];
  return s;
}

/** A step that runs until lap or a condition Zephyr can't watch for, so it's ridden at the open length. */
export function givenOpenLength(message: FITMessage): boolean {
  const hasValue = fitInt(message, F.durationValue) !== undefined;
  const type = fitInt(message, F.durationType) ?? 0;
  return type === 0 || type === 28 || type === 1 ? !hasValue : true;
}

function duration(message: FITMessage, intensity: number, label: string, notes: string[]): number {
  const value = fitInt(message, F.durationValue);
  const open = intensity === 2 || intensity === 3 ? OPEN_WARMUP_SEC : OPEN_STEP_SEC;
  const type = fitInt(message, F.durationType) ?? 0;
  if ((type === 0 || type === 28) && value !== undefined) return int(round(value / 1000));
  if (type === 1 && value !== undefined) {
    const d = int(round(value / 100 / ASSUMED_SPEED_MS));
    notes.push(`${label} is ${distance(value)}, timed at 30 km/h: ${minutes(d)} here.`);
    return d;
  }
  if (type === 5) notes.push(`${label} runs until you press lap; it's ${minutes(open)} here.`);
  else notes.push(`${label} ends on a heart-rate, power or calorie condition Zephyr can't watch for; it's ${minutes(open)} here.`);
  return open;
}

/** Power holds in ERG; heart rate, cadence and anything else ride free. Returns a cue naming a heart-rate target. */
function applyTarget(
  message: FITMessage,
  input: WorkoutStep,
  label: string,
  context: WorkoutImportContext,
  notes: string[],
): { step: WorkoutStep; cue?: string } {
  let s = input;
  const type = fitInt(message, F.targetType) ?? 2;
  const low = fitInt(message, F.customLow);
  const high = fitInt(message, F.customHigh);
  const targetValue = fitInt(message, F.targetValue) ?? 0;
  switch (type) {
    case 4:
    case 7:
    case 8:
    case 9:
    case 10: {
      const p = power(targetValue, low, high, context.ftp);
      if (p) s = makeStep("steady", s.durationSec, wholePercent(p[0]), wholePercent(p[1]));
      else notes.push(`${label}'s power target couldn't be read; it's a free ride here.`);
      break;
    }
    case 1:
    case 13: {
      const hr = heartRate(targetValue, low, high, context);
      if (hr) {
        s = { ...s, powerLow: hr[0], powerHigh: hr[0] };
        notes.push(`${label} has a heart-rate target; it's a free ride at an expected ${int(round(hr[0] * 100))}%.`);
        return { step: s, cue: hr[1] };
      }
      notes.push(`${label}'s heart-rate target couldn't be read; it's a free ride here.`);
      break;
    }
    case 3: {
      const c = cadence(low, high);
      s = { ...s };
      if (c === undefined) delete s.cadence;
      else s.cadence = c;
      break;
    }
    case 2:
      break;
    default:
      notes.push(`${label}'s ${targetName(type)} target can't be held on a trainer; it's a free ride here.`);
  }
  return { step: s };
}

/** Zone 1–7 when there's no custom range; custom values up to 1000 are % of FTP, above it watts plus 1000. */
function power(zone: number, low: number | undefined, high: number | undefined, ftp: number): [number, number] | undefined {
  const share = (raw: number): number | undefined => (raw > 1000 ? (ftp > 0 ? (raw - 1000) / ftp : undefined) : raw / 100);
  if (low !== undefined && high !== undefined && (low > 0 || high > 0)) {
    const lower = share(low);
    const upper = share(high);
    if (lower !== undefined && upper !== undefined) return [Math.min(lower, upper), Math.max(lower, upper)];
  }
  return FIT_POWER_ZONES[zone];
}

/** A zone 1–5, or a custom range: up to 100 is % of max heart rate, above it beats plus 100. */
function heartRate(
  zone: number,
  low: number | undefined,
  high: number | undefined,
  context: WorkoutImportContext,
): [number, string] | undefined {
  const bpm = (raw: number) => (raw > 100 ? raw - 100 : (raw / 100) * context.maxHeartRate);
  if (low !== undefined && high !== undefined && (low > 0 || high > 0)) {
    const lower = bpm(Math.min(low, high));
    const upper = bpm(Math.max(low, high));
    const fraction = (lower + upper) / 2 / context.thresholdHeartRate;
    let zoneIndex = 1;
    for (const z of HEART_RATE_ZONES) if (fraction >= z.lower) zoneIndex = z.index;
    return [FIT_HEART_RATE_EFFORT[zoneIndex] ?? FREE_RIDE_EFFORT, `Heart rate ${int(round(lower))}–${int(round(upper))} bpm`];
  }
  const effort = FIT_HEART_RATE_EFFORT[zone];
  return effort === undefined ? undefined : [effort, `Heart rate zone ${zone}`];
}

function cadence(low: number | undefined, high: number | undefined): number | undefined {
  if (low !== undefined && high !== undefined && low > 0 && high > 0) return int(round((low + high) / 2));
  if (low !== undefined && low > 0) return low;
  if (high !== undefined && high > 0) return high;
  return undefined;
}

function minutes(seconds: number): string {
  if (seconds < 60) return `${seconds} s`;
  return seconds % 60 === 0 ? `${Math.trunc(seconds / 60)} min` : `${Math.trunc(seconds / 60)} min ${seconds % 60} s`;
}

function distance(centimetres: number): string {
  const km = centimetres / 100_000;
  return km >= 1 ? `${formatFixed(km, 1)} km` : `${int(round(centimetres / 100))} m`;
}

function sportName(sport: number): string {
  return { 1: "running", 5: "swimming", 11: "walking", 10: "training" }[sport] ?? "non-cycling";
}

function targetName(type: number): string {
  if (type === 0 || type === 12) return "speed";
  return { 5: "grade", 6: "resistance", 11: "swim stroke" }[type] ?? "unknown";
}
