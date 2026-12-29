// A workout file read into the rider's own workouts (WorkoutImport.swift): Zwift (.zwo), ERG and MRC course files and
// FIT workouts, written in the catalog's notation with a line for anything that couldn't be kept as written. Backs
// `POST /api/workouts/import`.
import type { WorkoutStep } from "../core/models";
import { trimWhitespace, trimWhitespaceAndNewlines } from "../core/swift";
import type { CustomWorkout } from "./classify";
import { readCourseFile } from "./courseFileReader";
import { readFITWorkout } from "./fitWorkoutReader";
import { type Parsed, piecesNotation, placeRamps, prune } from "./importPieces";
import { parseNotation } from "./notation";
import { decodeLatin1, decodeUTF8 } from "./text";
import { readZwo } from "./zwoReader";

export type ImportFormat = "zwo" | "erg" | "mrc" | "fit";

export const IMPORT_FORMAT_TITLES: Record<ImportFormat, string> = {
  zwo: "Zwift workout",
  erg: "ERG file",
  mrc: "MRC file",
  fit: "FIT workout",
};

export interface WorkoutImport {
  format: ImportFormat;
  fileName: string;
  name: string;
  description: string;
  notation: string;
  /** What wasn't kept as written, in riding order: one sentence each. */
  notes: string[];
  /** Some steps ran until lap or a condition and were given a length, worth a look in the builder. */
  adjustedOpenSteps: boolean;
}

/** What turns absolute numbers in a file into shares of FTP. */
export interface WorkoutImportContext {
  ftp: number;
  maxHeartRate: number;
  thresholdHeartRate: number;
}

export function importContext(ftp: number, maxHeartRate = 190, thresholdHeartRate?: number): WorkoutImportContext {
  return { ftp, maxHeartRate, thresholdHeartRate: thresholdHeartRate ?? maxHeartRate * 0.9 };
}

/** The rider's own: their FTP and heart rates (AthleteProfile.thresholdHeartRate). */
export function importContextFor(
  profile: { maxHeartRate: number; thresholdHeartRateOverride?: number },
  ftp: number,
): WorkoutImportContext {
  return importContext(ftp, profile.maxHeartRate, profile.thresholdHeartRateOverride ?? profile.maxHeartRate * 0.9);
}

export type WorkoutImportErrorKind = "unsupported" | "unreadable" | "notCycling" | "notAWorkout" | "noSteps";

/** Each refusal and its sentence, as the apps show it; `toJSON` gives the shape the goldens compare. */
export class WorkoutImportError extends Error {
  private constructor(
    readonly kind: WorkoutImportErrorKind,
    readonly fileName: string,
    readonly format?: ImportFormat,
    readonly reason?: string,
    readonly sport?: string,
  ) {
    super();
    this.message = this.description;
  }

  static unsupported = (fileName: string) => new WorkoutImportError("unsupported", fileName);
  static unreadable = (fileName: string, format: ImportFormat, reason: string) =>
    new WorkoutImportError("unreadable", fileName, format, reason);
  static notCycling = (fileName: string, sport: string) => new WorkoutImportError("notCycling", fileName, undefined, undefined, sport);
  static notAWorkout = (fileName: string) => new WorkoutImportError("notAWorkout", fileName);
  static noSteps = (fileName: string) => new WorkoutImportError("noSteps", fileName);

  get description(): string {
    const file = this.fileName;
    switch (this.kind) {
      case "unsupported":
        return `“${file}” isn't a workout file Zephyr reads. Import a Zwift workout (.zwo), an ERG or MRC file, or a FIT workout.`;
      case "unreadable":
        return `“${file}” isn't a readable ${IMPORT_FORMAT_TITLES[this.format!]}: ${this.reason}.`;
      case "notCycling":
        return `“${file}” is a ${this.sport} workout; Zephyr imports cycling workouts.`;
      case "notAWorkout":
        return `“${file}” is a FIT file but not a workout, such as a recorded ride. Import a FIT workout file.`;
      case "noSteps":
        return `“${file}” has no steps to ride.`;
    }
  }

  toJSON() {
    const out: Record<string, string> = { kind: this.kind, fileName: this.fileName, message: this.description };
    if (this.format !== undefined) out.format = this.format;
    if (this.reason !== undefined) out.reason = this.reason;
    if (this.sport !== undefined) out.sport = this.sport;
    return out;
  }
}

function strippedPath(path: string): string {
  let p = path;
  while (p.length > 1 && p.endsWith("/")) p = p.slice(0, -1);
  return p;
}

/** `NSString.pathExtension`: after the last dot of the last component, never leading, empty or with a space. */
export function pathExtension(path: string): string {
  const p = strippedPath(path);
  const component = p.slice(p.lastIndexOf("/") + 1);
  const dot = component.lastIndexOf(".");
  if (dot <= 0) return "";
  const ext = component.slice(dot + 1);
  return ext === "" || ext.includes(" ") ? "" : ext;
}

/** `NSString.deletingPathExtension`. */
export function deletingPathExtension(path: string): string {
  const p = strippedPath(path);
  const ext = pathExtension(p);
  return ext === "" ? p : p.slice(0, p.length - ext.length - 1);
}

export function formatFromFileName(fileName: string): ImportFormat | undefined {
  const ext = pathExtension(fileName).toLowerCase();
  return ext === "zwo" || ext === "erg" || ext === "mrc" || ext === "fit" ? ext : undefined;
}

/** Recognises a file by its first bytes when its extension says nothing. */
export function sniffFormat(bytes: Uint8Array): ImportFormat | undefined {
  const head = bytes.subarray(0, 512);
  if (head.length >= 12 && head[8] === 0x2e && head[9] === 0x46 && head[10] === 0x49 && head[11] === 0x54) return "fit";
  // The markers are ASCII, so reading the head as Latin-1 finds them whatever the encoding.
  const text = decodeLatin1(head).toLowerCase();
  if (text.includes("<workout_file")) return "zwo";
  if (text.includes("[course header]")) return text.includes("percent") ? "mrc" : "erg";
  return undefined;
}

/** `String(data:encoding: .utf8) ?? .isoLatin1`; Foundation drops a UTF-8 byte order mark. */
function text(bytes: Uint8Array): string {
  const utf8 = decodeUTF8(bytes);
  return utf8 === undefined ? decodeLatin1(bytes) : utf8.replace(/^\uFEFF/, "");
}

export function importWorkout(bytes: Uint8Array, fileName: string, context: WorkoutImportContext): WorkoutImport {
  const format = formatFromFileName(fileName) ?? sniffFormat(bytes);
  if (!format) throw WorkoutImportError.unsupported(fileName);
  let parsed: Parsed;
  if (format === "zwo") parsed = readZwo(text(bytes), fileName);
  else if (format === "fit") parsed = readFITWorkout(bytes, fileName, context);
  else parsed = readCourseFile(text(bytes), fileName, format, context);
  const pieces = placeRamps(prune(parsed.pieces));
  if (pieces.length === 0) throw WorkoutImportError.noSteps(fileName);
  const fallback = trimWhitespace(deletingPathExtension(fileName));
  const name = parsed.name === undefined ? "" : trimWhitespaceAndNewlines(parsed.name);
  const seen = new Set<string>();
  return {
    format,
    fileName,
    name: name === "" ? fallback : name,
    description: parsed.description === undefined ? "" : trimWhitespaceAndNewlines(parsed.description),
    notation: piecesNotation(pieces),
    notes: parsed.notes.filter((n) => (seen.has(n) ? false : (seen.add(n), true))),
    adjustedOpenSteps: parsed.adjustedOpenSteps,
  };
}

export function importSteps(imported: WorkoutImport): WorkoutStep[] {
  try {
    return parseNotation(imported.notation);
  } catch {
    return [];
  }
}

/** The workout as it will be saved, under the given name and description; `id` is a fresh `custom-…` id. */
export function importedCustomWorkout(
  imported: WorkoutImport,
  id: string,
  updatedAt: string,
  name?: string,
  notes?: string,
): CustomWorkout {
  return {
    id,
    name: trimWhitespaceAndNewlines(name ?? imported.name),
    notation: imported.notation,
    notes: trimWhitespaceAndNewlines(notes ?? imported.description),
    updatedAt,
  };
}
