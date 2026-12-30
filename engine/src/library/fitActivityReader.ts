// A recorded ride's FIT read back into the activity's streams, laps and figures, as the app's RideRecorder makes
// them: one sample a second while the timer runs, figures computed from the samples and the device's own ignored.
import { fromMs } from "../core/calendar";
import type { ActivityStreams, Lap, Sport } from "../core/models";
import { decodeFIT, fitInt, type FITMessage } from "./fitDecoder";

/** FIT time counts from 1989-12-31 00:00 UTC. */
export const FIT_EPOCH_OFFSET_S = 631_065_600;
/** Longer gaps between records than this are a pause, not smart recording to fill in. */
export const FIT_MAX_FILL_S = 60;
/** Altitude changes smaller than this are sensor noise, not climbing. */
export const FIT_CLIMB_HYSTERESIS_M = 1;

const SEMICIRCLE_DEG = 180 / 2 ** 31;
const TIMER_STOPS = new Set([1, 4, 8, 9]);

/** What a FIT says about a ride: everything an activity carries but its id, source and name. */
export interface FITRide {
  startDate: string;
  sport: Sport;
  durationSec: number;
  movingSec?: number;
  distanceM?: number;
  elevationM?: number;
  avgHeartRate?: number;
  maxHeartRate?: number;
  avgCadence?: number;
  kilojoules?: number;
  streams: ActivityStreams;
  laps: Lap[];
}

interface Sample {
  t: number;
  power?: number;
  heartRate?: number;
  cadence?: number;
  distance?: number;
  altitude?: number;
  speed?: number;
  lat?: number;
  lon?: number;
}

function sample(m: FITMessage, t: number): Sample {
  const lat = fitInt(m, 0);
  const lon = fitInt(m, 1);
  const enhancedAltitude = fitInt(m, 78);
  const altitude = enhancedAltitude ?? fitInt(m, 2);
  const speed = fitInt(m, 73) ?? fitInt(m, 6);
  const distance = fitInt(m, 5);
  return {
    t,
    power: fitInt(m, 7),
    heartRate: fitInt(m, 3),
    cadence: fitInt(m, 4),
    distance: distance === undefined ? undefined : distance / 100,
    altitude: altitude === undefined ? undefined : altitude / 5 - 500,
    speed: speed === undefined ? undefined : speed / 1000,
    ...(lat !== undefined && lon !== undefined ? { lat: lat * SEMICIRCLE_DEG, lon: lon * SEMICIRCLE_DEG } : {}),
  };
}

/** Records in time order, one per second (a later record in the same second fills what the earlier lacked). */
function records(messages: FITMessage[]): Sample[] {
  const out: Sample[] = [];
  let last: number | undefined;
  for (const m of messages) {
    if (m.global !== 20) continue;
    // Compressed-timestamp records arrive without field 253: a second after the one before.
    const stamp = fitInt(m, 253);
    const t = stamp ?? (last === undefined ? undefined : last + 1);
    if (t === undefined || (last !== undefined && t < last)) continue;
    const s = sample(m, t);
    if (t === last) {
      const prev = out[out.length - 1]!;
      for (const [k, v] of Object.entries(s)) if (v !== undefined) (prev as unknown as Record<string, number>)[k] = v;
    } else out.push(s);
    last = t;
  }
  return out;
}

/** Spans when the device's timer was stopped, so the gap across them isn't filled. */
function stoppedSpans(messages: FITMessage[]): [number, number][] {
  const spans: [number, number][] = [];
  let stoppedAt: number | undefined;
  for (const m of messages) {
    if (m.global !== 21 || fitInt(m, 0) !== 0) continue;
    const t = fitInt(m, 253);
    const type = fitInt(m, 1);
    if (t === undefined || type === undefined) continue;
    if (TIMER_STOPS.has(type)) stoppedAt ??= t;
    else if (type === 0 && stoppedAt !== undefined) {
      spans.push([stoppedAt, t]);
      stoppedAt = undefined;
    }
  }
  return spans;
}

const lerp = (a: number | undefined, b: number | undefined, f: number) =>
  a === undefined || b === undefined ? a : a + (b - a) * f;

/** Every second between two records of smart recording, the sensors held and the position eased across. */
function filled(raw: Sample[], spans: [number, number][]): Sample[] {
  const out: Sample[] = [];
  for (let k = 0; k < raw.length; k++) {
    const b = raw[k]!;
    const a = raw[k - 1];
    if (a && b.t - a.t > 1 && b.t - a.t <= FIT_MAX_FILL_S && !spans.some(([s, e]) => s < b.t && e > a.t)) {
      for (let t = a.t + 1; t < b.t; t++) {
        const f = (t - a.t) / (b.t - a.t);
        out.push({
          t,
          power: a.power,
          heartRate: a.heartRate,
          cadence: a.cadence,
          speed: a.speed,
          distance: lerp(a.distance, b.distance, f),
          altitude: lerp(a.altitude, b.altitude, f),
          lat: lerp(a.lat, b.lat, f),
          lon: lerp(a.lon, b.lon, f),
        });
      }
    }
    out.push(b);
  }
  return out;
}

/** A continuous channel with its gaps carried from the last value (the first value before it starts). */
function carried(values: (number | undefined)[]): number[] | undefined {
  const first = values.find((v) => v !== undefined);
  if (first === undefined) return undefined;
  let last = first;
  return values.map((v) => (last = v ?? last));
}

function average(values: number[]): number | undefined {
  if (values.length === 0) return undefined;
  let total = 0;
  for (const v of values) total += v;
  return total / values.length;
}

export function elevationGain(altitude: readonly number[]): number {
  let gain = 0;
  let ref = altitude[0] ?? 0;
  for (const h of altitude) {
    if (h - ref >= FIT_CLIMB_HYSTERESIS_M) {
      gain += h - ref;
      ref = h;
    } else if (ref - h >= FIT_CLIMB_HYSTERESIS_M) ref = h;
  }
  return gain;
}

function sportOf(messages: FITMessage[]): Sport {
  const session = messages.find((m) => m.global === 18);
  const sport = session ? fitInt(session, 5) : 2;
  if (sport !== 2 && sport !== undefined) return "other";
  const sub = session ? fitInt(session, 6) : undefined;
  return sub === 58 || sub === 6 ? "virtualRide" : "ride";
}

/**
 * The ride a FIT recorded, or undefined when it holds no records (a workout or course file). Throws
 * FITDecodeFailure when the bytes aren't a readable FIT.
 */
export function readFITRide(bytes: Uint8Array): FITRide | undefined {
  const messages = decodeFIT(bytes);
  const raw = records(messages);
  if (raw.length === 0) return undefined;
  const session = messages.find((m) => m.global === 18);
  const start = Math.min(raw[0]!.t, (session && fitInt(session, 2)) ?? raw[0]!.t);
  const samples = filled(raw, stoppedSpans(messages));
  const time = samples.map((s) => s.t - start);

  const streams: ActivityStreams = { time };
  const power = samples.some((s) => s.power !== undefined) ? samples.map((s) => s.power ?? 0) : undefined;
  const heartRate = samples.some((s) => (s.heartRate ?? 0) > 0) ? samples.map((s) => s.heartRate ?? 0) : undefined;
  const cadence = samples.some((s) => (s.cadence ?? 0) > 0) ? samples.map((s) => s.cadence ?? 0) : undefined;
  let distance = carried(samples.map((s) => s.distance));
  if (!distance && samples.some((s) => s.speed !== undefined)) {
    let metres = 0;
    distance = samples.map((s, k) => (metres += k === 0 ? 0 : (s.speed ?? 0) * (s.t - samples[k - 1]!.t)));
  }
  const altitude = carried(samples.map((s) => s.altitude));
  const lats = carried(samples.map((s) => s.lat));
  const lons = carried(samples.map((s) => s.lon));
  if (power) streams.power = power;
  if (heartRate) streams.heartRate = heartRate;
  if (cadence) streams.cadence = cadence;
  if (lats && lons) streams.latlng = lats.map((lat, k) => [lat, lons[k]!]);
  if (distance) streams.distance = distance;
  if (altitude) streams.altitude = altitude;

  const durationSec = time[time.length - 1]! + 1;
  const ride: FITRide = { startDate: fromMs((start + FIT_EPOCH_OFFSET_S) * 1000), sport: sportOf(messages), durationSec, streams, laps: [] };
  if (durationSec > samples.length) ride.movingSec = samples.length;
  if (distance) ride.distanceM = distance[distance.length - 1]!;
  if (altitude) ride.elevationM = elevationGain(altitude);
  if (heartRate) {
    ride.avgHeartRate = average(heartRate.filter((h) => h > 0));
    ride.maxHeartRate = Math.max(...heartRate);
  }
  if (cadence) ride.avgCadence = average(cadence.filter((c) => c > 0));
  if (power) ride.kilojoules = power.reduce((a, b) => a + b, 0) / 1000;
  ride.laps = laps(messages, time, start, power, heartRate);
  return ride;
}

/** Laps as sample ranges, averaged from the samples; one lap over the whole ride is no laps, as the app records it. */
function laps(messages: FITMessage[], time: number[], start: number, power?: number[], heartRate?: number[]): Lap[] {
  const index = (offset: number) => {
    const k = time.findIndex((t) => t >= offset);
    return k < 0 ? time.length : k;
  };
  const out: Lap[] = [];
  for (const m of messages) {
    if (m.global !== 19) continue;
    const lapStart = fitInt(m, 2);
    const elapsedMs = fitInt(m, 7);
    if (lapStart === undefined || elapsedMs === undefined) continue;
    const from = index(lapStart - start);
    const to = index(lapStart - start + elapsedMs / 1000);
    if (to <= from) continue;
    const lap: Lap = { startSec: from, durationSec: to - from };
    const watts = power && average(power.slice(from, to));
    const beats = heartRate && average(heartRate.slice(from, to).filter((h) => h > 0));
    if (watts !== undefined) lap.avgPower = watts;
    if (beats !== undefined) lap.avgHeartRate = beats;
    out.push(lap);
  }
  if (out.length === 1 && out[0]!.startSec === 0 && out[0]!.durationSec === time.length) return [];
  return out;
}
