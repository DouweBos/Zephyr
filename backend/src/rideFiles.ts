// Ride files a rider uploads on the web: .fit through the engine's FIT reader, .gpx and .tcx read here into the same
// per-second ride, so the history scores and charts them like any recorded ride.
import { elevationGain, FIT_MAX_FILL_S, type FITRide, fromMs, type Lap } from "@zephyr/engine";
import { readRide } from "./planning/fitRide";

export type RideFormat = "fit" | "gpx" | "tcx";

export class RideFileError extends Error {}

export function rideFormat(fileName: string): RideFormat | null {
  const ext = fileName.toLowerCase().split(".").pop();
  return ext === "fit" || ext === "gpx" || ext === "tcx" ? ext : null;
}

interface Point {
  t: number;
  lat?: number;
  lon?: number;
  altitude?: number;
  distance?: number;
  heartRate?: number;
  cadence?: number;
  power?: number;
}

const decodeEntities = (s: string) =>
  s.replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&amp;/g, "&");

/** The text of the first `<tag>` (any namespace prefix) inside `xml`. */
function tag(xml: string, name: string): string | undefined {
  const m = new RegExp(`<(?:[\\w-]+:)?${name}(?:\\s[^>]*)?>([\\s\\S]*?)</(?:[\\w-]+:)?${name}>`).exec(xml);
  return m ? decodeEntities(m[1]!.replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, "$1").trim()) : undefined;
}

function blocks(xml: string, name: string): string[] {
  const re = new RegExp(`<(?:[\\w-]+:)?${name}(?:\\s[^>]*)?(?:/>|>[\\s\\S]*?</(?:[\\w-]+:)?${name}>)`, "g");
  return xml.match(re) ?? [];
}

function attr(element: string, name: string): string | undefined {
  return new RegExp(`\\s${name}\\s*=\\s*["']([^"']*)["']`).exec(element)?.[1];
}

function number(text: string | undefined): number | undefined {
  if (text === undefined || text === "") return undefined;
  const n = Number(text);
  return Number.isFinite(n) ? n : undefined;
}

function seconds(text: string | undefined): number | undefined {
  const ms = text ? Date.parse(text) : NaN;
  return Number.isFinite(ms) ? Math.floor(ms / 1000) : undefined;
}

function readGPX(xml: string): { name?: string; points: Point[] } {
  const trk = blocks(xml, "trk")[0] ?? xml;
  const points: Point[] = [];
  for (const p of blocks(trk, "trkpt")) {
    const t = seconds(tag(p, "time"));
    if (t === undefined) continue;
    points.push({
      t,
      lat: number(attr(p, "lat")),
      lon: number(attr(p, "lon")),
      altitude: number(tag(p, "ele")),
      heartRate: number(tag(p, "hr")),
      cadence: number(tag(p, "cad")),
      power: number(tag(p, "power") ?? tag(p, "PowerInWatts")),
    });
  }
  return { name: tag(trk, "name"), points };
}

function readTCX(xml: string): { name?: string; points: Point[]; lapStarts: [number, number][]; sport?: string } {
  const activity = blocks(xml, "Activity")[0] ?? xml;
  const points: Point[] = [];
  const lapStarts: [number, number][] = [];
  for (const lap of blocks(activity, "Lap")) {
    const start = seconds(attr(lap, "StartTime"));
    const total = number(tag(lap, "TotalTimeSeconds"));
    if (start !== undefined && total !== undefined) lapStarts.push([start, total]);
    for (const p of blocks(lap, "Trackpoint")) {
      const t = seconds(tag(p, "Time"));
      if (t === undefined) continue;
      const hr = tag(p, "HeartRateBpm");
      points.push({
        t,
        lat: number(tag(p, "LatitudeDegrees")),
        lon: number(tag(p, "LongitudeDegrees")),
        altitude: number(tag(p, "AltitudeMeters")),
        distance: number(tag(p, "DistanceMeters")),
        heartRate: number(hr ? (tag(hr, "Value") ?? hr) : undefined),
        cadence: number(tag(p, "Cadence")),
        power: number(tag(p, "Watts")),
      });
    }
  }
  return { name: tag(activity, "Notes"), points, lapStarts, sport: attr(activity, "Sport") };
}

const lerp = (a: number | undefined, b: number | undefined, f: number) => (a === undefined || b === undefined ? a : a + (b - a) * f);

/** One point per second in time order; gaps up to a minute filled as the FIT reader fills smart recording, longer ones a pause. */
function perSecond(raw: Point[]): Point[] {
  const sorted = [...raw].sort((a, b) => a.t - b.t);
  const merged: Point[] = [];
  for (const p of sorted) {
    const last = merged.at(-1);
    if (last && last.t === p.t) Object.assign(last, Object.fromEntries(Object.entries(p).filter(([, v]) => v !== undefined)));
    else merged.push({ ...p });
  }
  const out: Point[] = [];
  for (let k = 0; k < merged.length; k++) {
    const a = merged[k - 1];
    const b = merged[k]!;
    if (a && b.t - a.t > 1 && b.t - a.t <= FIT_MAX_FILL_S) {
      for (let t = a.t + 1; t < b.t; t++) {
        const f = (t - a.t) / (b.t - a.t);
        out.push({
          t, power: a.power, heartRate: a.heartRate, cadence: a.cadence,
          lat: lerp(a.lat, b.lat, f), lon: lerp(a.lon, b.lon, f), altitude: lerp(a.altitude, b.altitude, f), distance: lerp(a.distance, b.distance, f),
        });
      }
    }
    out.push(b);
  }
  return out;
}

function carried(values: (number | undefined)[]): number[] | undefined {
  const first = values.find((v) => v !== undefined);
  if (first === undefined) return undefined;
  let last = first;
  return values.map((v) => (last = v ?? last));
}

const average = (xs: number[]) => (xs.length ? xs.reduce((a, b) => a + b, 0) / xs.length : undefined);

function metresBetween(a: number[], b: number[]): number {
  const rad = Math.PI / 180;
  const dLat = (b[0]! - a[0]!) * rad;
  const dLon = (b[1]! - a[1]!) * rad;
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(a[0]! * rad) * Math.cos(b[0]! * rad) * Math.sin(dLon / 2) ** 2;
  return 2 * 6_371_000 * Math.asin(Math.sqrt(h));
}

/** The ride the points recorded, shaped as the FIT reader shapes one. */
function rideFrom(raw: Point[], lapStarts: [number, number][] = [], sport: FITRide["sport"] = "ride"): FITRide | null {
  const samples = perSecond(raw);
  if (samples.length < 2) return null;
  const start = samples[0]!.t;
  const time = samples.map((s) => s.t - start);
  const streams: FITRide["streams"] = { time };
  const power = samples.some((s) => s.power !== undefined) ? samples.map((s) => s.power ?? 0) : undefined;
  const heartRate = samples.some((s) => (s.heartRate ?? 0) > 0) ? samples.map((s) => s.heartRate ?? 0) : undefined;
  const cadence = samples.some((s) => (s.cadence ?? 0) > 0) ? samples.map((s) => s.cadence ?? 0) : undefined;
  const lats = carried(samples.map((s) => s.lat));
  const lons = carried(samples.map((s) => s.lon));
  const latlng = lats && lons ? lats.map((lat, k) => [lat, lons[k]!]) : undefined;
  let distance = carried(samples.map((s) => s.distance));
  if (!distance && latlng) {
    let metres = 0;
    distance = latlng.map((p, k) => (metres += k === 0 ? 0 : metresBetween(latlng[k - 1]!, p)));
  }
  const altitude = carried(samples.map((s) => s.altitude));
  if (power) streams.power = power;
  if (heartRate) streams.heartRate = heartRate;
  if (cadence) streams.cadence = cadence;
  if (latlng) streams.latlng = latlng;
  if (distance) streams.distance = distance;
  if (altitude) streams.altitude = altitude;
  const durationSec = time.at(-1)! + 1;
  const ride: FITRide = { startDate: fromMs(start * 1000), sport, durationSec, streams, laps: [] };
  if (durationSec > samples.length) ride.movingSec = samples.length;
  if (distance) ride.distanceM = distance.at(-1)!;
  if (altitude) ride.elevationM = elevationGain(altitude);
  if (heartRate) {
    ride.avgHeartRate = average(heartRate.filter((h) => h > 0));
    ride.maxHeartRate = Math.max(...heartRate);
  }
  if (cadence) ride.avgCadence = average(cadence.filter((c) => c > 0));
  if (power) ride.kilojoules = power.reduce((a, b) => a + b, 0) / 1000;
  ride.laps = lapsFrom(lapStarts, time, start, power, heartRate);
  return ride;
}

/** One lap over the whole ride is no laps, as the FIT reader and the apps record it. */
function lapsFrom(lapStarts: [number, number][], time: number[], start: number, power?: number[], heartRate?: number[]): Lap[] {
  const index = (offset: number) => {
    const k = time.findIndex((t) => t >= offset);
    return k < 0 ? time.length : k;
  };
  const out: Lap[] = [];
  for (const [lapStart, total] of lapStarts) {
    const from = index(lapStart - start);
    const to = index(lapStart - start + total);
    if (to <= from) continue;
    const lap: Lap = { startSec: from, durationSec: to - from };
    const watts = power && average(power.slice(from, to));
    const beats = heartRate && average(heartRate.slice(from, to).filter((h) => h > 0));
    if (watts !== undefined) lap.avgPower = watts;
    if (beats !== undefined) lap.avgHeartRate = beats;
    out.push(lap);
  }
  return out.length === 1 ? [] : out;
}

/** The ride in a file and the name it carried; throws RideFileError with the sentence the web shows. */
export function readRideFile(bytes: Uint8Array, format: RideFormat): { ride: FITRide; name?: string } {
  if (format === "fit") {
    const ride = readRide(bytes);
    if (ride === "unreadable") throw new RideFileError("That isn't a FIT file Zephyr can read.");
    if (ride === "noRide") throw new RideFileError("That FIT file holds no ride (a workout or course file?).");
    return { ride };
  }
  const xml = new TextDecoder().decode(bytes);
  if (format === "gpx") {
    if (!/<gpx[\s>]/.test(xml)) throw new RideFileError("That isn't a GPX file.");
    const { name, points } = readGPX(xml);
    const ride = rideFrom(points);
    if (!ride) throw new RideFileError("That GPX file has no timed track points, so it's a route, not a ride.");
    return { ride, name };
  }
  if (!/<TrainingCenterDatabase[\s>]/.test(xml)) throw new RideFileError("That isn't a TCX file.");
  const { name, points, lapStarts, sport } = readTCX(xml);
  const ride = rideFrom(points, lapStarts, sport && sport !== "Biking" ? "other" : "ride");
  if (!ride) throw new RideFileError("That TCX file has no timed track points.");
  return { ride, name };
}
