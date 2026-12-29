// ERG and MRC course files (CourseFileReader.swift): a `[COURSE HEADER]` of `KEY = value` lines and a units line,
// `[COURSE DATA]` time–target points joined by straight lines, and optional `[COURSE TEXT]` messages. ERG targets are
// watts against the header's FTP or else the rider's; MRC targets are % of FTP.
import type { WorkoutCue, WorkoutStep } from "../core/models";
import { int, parseDouble, round, split, trimWhitespace } from "../core/swift";
import { emptyParsed, foldRepeats, type Parsed, wholePercent } from "./importPieces";
import { isRamp, makeStep } from "./notation";
import { deletingPathExtension, type ImportFormat, WorkoutImportError, type WorkoutImportContext } from "./workoutImport";

type Section = "none" | "header" | "data" | "text";

interface Course {
  header: Map<string, string>;
  units: string;
  points: { time: number; value: number }[];
  messages: { second: number; text: string }[];
  hasData: boolean;
}

/** Character.isWhitespace: Unicode White_Space. */
const WHITE = /[\t\n\u000B\u000C\r \u0085\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000]/u;
/** CharacterSet.newlines, each a separator of its own (so CRLF gives an empty line between). */
const NEWLINE_SPLIT = /[\n\u000B\u000C\r\u0085\u2028\u2029]/;

function section(heading: string): Section {
  const key = [...heading.toUpperCase()].filter((c) => !WHITE.test(c)).join("");
  return key === "[COURSEHEADER]" ? "header" : key === "[COURSEDATA]" ? "data" : key === "[COURSETEXT]" ? "text" : "none";
}

function secondsPerUnit(course: Course): number {
  if (course.units.includes("MILLISECOND") || split(course.units, " ").includes("MS")) return 0.001;
  return course.units.includes("SECOND") ? 1 : 60;
}

export function readCourseFile(text: string, fileName: string, format: ImportFormat, context: WorkoutImportContext): Parsed {
  const fail = (reason: string) => WorkoutImportError.unreadable(fileName, format, reason);
  const course = parse(text, fail);
  if (!course.hasData) throw fail("it has no [COURSE DATA] section");
  if (course.points.length < 2) throw WorkoutImportError.noSteps(fileName);

  const parsed = emptyParsed();
  const percent = course.units.includes("PERCENT") || (!course.units.includes("WATT") && format === "mrc");
  let ftp = 1.0;
  if (!percent) {
    const raw = course.header.get("FTP");
    const value = raw === undefined ? null : parseDouble(raw);
    if (value !== null && value > 0) ftp = value;
    else if (context.ftp > 0) {
      ftp = context.ftp;
      parsed.notes.push(`The file gives no FTP, so its watts were read against yours (${int(round(context.ftp))} W).`);
    } else throw fail("its targets are watts and it gives no FTP");
  }
  const steps = toSteps(course, (v) => wholePercent(percent ? v / 100 : v / ftp));
  attach(course.messages, steps, parsed.notes);
  parsed.pieces = foldRepeats(steps);
  const name = course.header.get("FILE NAME");
  if (name !== undefined) parsed.name = deletingPathExtension(name);
  const description = course.header.get("DESCRIPTION");
  if (description !== undefined) parsed.description = description;
  return parsed;
}

function parse(text: string, fail: (reason: string) => WorkoutImportError): Course {
  const course: Course = { header: new Map(), units: "", points: [], messages: [], hasData: false };
  let current: Section = "none";
  text.split(NEWLINE_SPLIT).forEach((raw, index) => {
    const line = trimWhitespace(raw);
    if (line === "" || line.startsWith(";") || line.startsWith("#")) return;
    if (line.startsWith("[")) {
      current = section(line);
      course.hasData = course.hasData || current === "data";
      return;
    }
    if (current === "header") readHeader(line, course);
    else if (current === "data") readPoint(line, index + 1, course, fail);
    else if (current === "text") readMessage(line, course);
  });
  return course;
}

function readPoint(line: string, number: number, course: Course, fail: (reason: string) => WorkoutImportError) {
  const parts: string[] = [];
  let currentPart = "";
  for (const c of line) {
    if (c === " " || c === "\t" || c === ",") {
      if (currentPart !== "") parts.push(currentPart);
      currentPart = "";
    } else currentPart += c;
  }
  if (currentPart !== "") parts.push(currentPart);
  const numbers = parts
    .slice(0, 2)
    .map(parseDouble)
    .filter((v): v is number => v !== null);
  if (numbers.length !== 2 || !numbers.every(Number.isFinite)) throw fail(`line ${number} isn't a time and a target`);
  const last = course.points[course.points.length - 1];
  if (last && numbers[0]! < last.time) throw fail(`its times go backwards at line ${number}`);
  course.points.push({ time: numbers[0]!, value: numbers[1]! });
}

function readMessage(line: string, course: Course) {
  const parts = line.split("\t");
  if (parts.length < 2) return;
  const second = parseDouble(trimWhitespace(parts[0]!));
  if (second === null) return;
  course.messages.push({ second: int(round(second)), text: parts[1]! });
}

function readHeader(line: string, course: Course) {
  const equals = line.indexOf("=");
  if (equals < 0) {
    course.units = line.toUpperCase();
    return;
  }
  course.header.set(trimWhitespace(line.slice(0, equals)).toUpperCase(), trimWhitespace(line.slice(equals + 1)));
}

/** A level segment is a steady step (merged with the one before at the same target), a sloped one a ramp. */
function toSteps(course: Course, share: (v: number) => number): WorkoutStep[] {
  const steps: WorkoutStep[] = [];
  const scale = secondsPerUnit(course);
  for (let k = 0; k + 1 < course.points.length; k++) {
    const start = course.points[k]!;
    const end = course.points[k + 1]!;
    if (!(end.time > start.time)) continue;
    const duration = int(round(end.time * scale)) - int(round(start.time * scale));
    if (!(duration > 0)) continue;
    const low = share(start.value);
    const high = share(end.value);
    const last = steps[steps.length - 1];
    if (low !== high) steps.push(makeStep("ramp", duration, low, high));
    else if (last && !isRamp(last) && last.powerLow === low) steps[steps.length - 1] = { ...last, durationSec: last.durationSec + duration };
    else steps.push(makeStep("steady", duration, low));
  }
  return steps;
}

/** Course text is timed from the start of the ride; each message becomes a cue on the step it falls in. */
function attach(messages: Course["messages"], steps: WorkoutStep[], notes: string[]) {
  let dropped = 0;
  for (const message of messages) {
    let start = 0;
    let index = -1;
    for (let k = 0; k < steps.length; k++) {
      if (message.second < start + steps[k]!.durationSec) {
        index = k;
        break;
      }
      start += steps[k]!.durationSec;
    }
    if (index < 0) {
      dropped += 1;
      continue;
    }
    let stepStart = 0;
    for (let k = 0; k < index; k++) stepStart += steps[k]!.durationSec;
    const cue: WorkoutCue = { offsetSec: message.second - stepStart, text: message.text };
    steps[index] = { ...steps[index]!, cues: [...steps[index]!.cues, cue] };
  }
  if (dropped > 0) notes.push(`${dropped} message${dropped === 1 ? " was" : "s were"} timed after the workout ends, not kept.`);
}
