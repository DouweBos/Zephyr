import { HttpError, isRecord } from "./http";

export type ActivitySource = "strava" | "garmin" | "zwift" | "intervals" | "zephyr" | "manual";
export type Sport = "ride" | "virtualRide" | "strength" | "other";

export interface Streams {
  time: number[];
  power: number[] | null;
  heartRate: number[] | null;
  cadence: number[] | null;
  latlng: [number, number][] | null;
  /** Metres ridden so far and height above sea level, for the activity's speed and elevation charts. */
  distance?: number[] | null;
  altitude?: number[] | null;
}

export interface Lap {
  startSec: number;
  durationSec: number;
  avgPower: number | null;
  avgHeartRate: number | null;
}

/** The normalized shape the Swift app decodes; every provider maps into this. */
export interface Activity {
  id: string;
  source: ActivitySource;
  externalId: string | null;
  name: string;
  sport: Sport;
  startDate: string;
  durationSec: number;
  movingSec: number | null;
  distanceM: number | null;
  elevationM: number | null;
  avgPower: number | null;
  normalizedPower: number | null;
  avgHeartRate: number | null;
  maxHeartRate: number | null;
  avgCadence: number | null;
  kilojoules: number | null;
  streams: Streams | null;
  laps: Lap[];
}

export type StepKind = "warmup" | "active" | "recovery" | "cooldown" | "rest";

export interface WorkoutStep {
  kind: StepKind;
  durationSec: number;
  targetWattsLow: number;
  targetWattsHigh: number;
  cadence: number | null;
}

/** Absolute watts, computed by the app from its current eFTP. */
export interface PlannedWorkout {
  id: string;
  date: string;
  name: string;
  description: string;
  ftp: number;
  steps: WorkoutStep[];
}

export interface WorkoutResult {
  id: string;
  externalId: string | null;
  status: "sent" | "unsupported" | "failed";
  message: string | null;
}

/** A finite number or null; providers send strings, NaN and 0-for-missing interchangeably. */
export function num(value: unknown): number | null {
  const n = typeof value === "string" && value.trim() !== "" ? Number(value) : value;
  return typeof n === "number" && Number.isFinite(n) ? n : null;
}

export function numArray(value: unknown): number[] | null {
  if (!Array.isArray(value) || value.length === 0) return null;
  return value.map((v) => num(v) ?? 0);
}

export function activityId(source: ActivitySource, externalId: string): string {
  return `${source}-${externalId}`;
}

/** Fills defaults so a partially mapped provider object always matches the contract. */
export function makeActivity(
  base: Pick<Activity, "source" | "externalId" | "name" | "sport" | "startDate" | "durationSec"> & Partial<Activity>,
): Activity {
  return {
    id: base.id ?? activityId(base.source, base.externalId ?? crypto.randomUUID()),
    source: base.source,
    externalId: base.externalId,
    name: base.name || "Ride",
    sport: base.sport,
    startDate: base.startDate,
    durationSec: Math.max(0, Math.round(base.durationSec)),
    movingSec: base.movingSec ?? null,
    distanceM: base.distanceM ?? null,
    elevationM: base.elevationM ?? null,
    avgPower: base.avgPower ?? null,
    normalizedPower: base.normalizedPower ?? null,
    avgHeartRate: base.avgHeartRate ?? null,
    maxHeartRate: base.maxHeartRate ?? null,
    avgCadence: base.avgCadence ?? null,
    kilojoules: base.kilojoules ?? null,
    streams: base.streams ?? null,
    laps: base.laps ?? [],
  };
}

/** 30 s rolling average, 4th power mean: the standard NP definition, for 1 Hz streams. */
export function normalizedPower(time: number[], power: number[] | null): number | null {
  if (!power || power.length < 30 || time.length !== power.length) return null;
  const window = 30;
  let sum = 0;
  let acc = 0;
  let count = 0;
  for (let i = 0; i < power.length; i += 1) {
    sum += power[i];
    if (i >= window) sum -= power[i - window];
    if (i >= window - 1) {
      acc += (sum / window) ** 4;
      count += 1;
    }
  }
  return count ? Math.round((acc / count) ** 0.25) : null;
}

export function isoFromEpochSeconds(seconds: number): string {
  return new Date(seconds * 1000).toISOString();
}

const STEP_KINDS: StepKind[] = ["warmup", "active", "recovery", "cooldown", "rest"];

function parseStep(raw: unknown): WorkoutStep {
  if (!isRecord(raw)) throw new HttpError("bad_request");
  const kind = raw.kind as StepKind;
  const durationSec = num(raw.durationSec);
  const low = num(raw.targetWattsLow);
  const high = num(raw.targetWattsHigh);
  const cadence = raw.cadence === null || raw.cadence === undefined ? null : num(raw.cadence);
  if (!STEP_KINDS.includes(kind) || durationSec === null || durationSec <= 0) throw new HttpError("bad_request");
  if (low === null || high === null || low < 0 || high < low) throw new HttpError("bad_request");
  if (raw.cadence !== null && raw.cadence !== undefined && cadence === null) throw new HttpError("bad_request");
  return { kind, durationSec, targetWattsLow: low, targetWattsHigh: high, cadence };
}

export const MAX_WORKOUTS_PER_PUSH = 50;

export function parsePlannedWorkouts(body: unknown): PlannedWorkout[] {
  if (!isRecord(body) || !Array.isArray(body.workouts)) throw new HttpError("bad_request");
  if (body.workouts.length > MAX_WORKOUTS_PER_PUSH) throw new HttpError("too_large");
  return body.workouts.map((raw) => {
    if (!isRecord(raw)) throw new HttpError("bad_request");
    const ftp = num(raw.ftp);
    if (typeof raw.id !== "string" || !raw.id) throw new HttpError("bad_request");
    if (typeof raw.date !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(raw.date)) throw new HttpError("bad_request");
    if (typeof raw.name !== "string" || typeof raw.description !== "string") throw new HttpError("bad_request");
    if (ftp === null || ftp <= 0) throw new HttpError("bad_request");
    if (!Array.isArray(raw.steps) || raw.steps.length === 0) throw new HttpError("bad_request");
    return { id: raw.id, date: raw.date, name: raw.name, description: raw.description, ftp, steps: raw.steps.map(parseStep) };
  });
}
