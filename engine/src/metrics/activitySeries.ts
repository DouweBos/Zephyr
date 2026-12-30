// An activity's streams as chart lines, each averaged into at most a few hundred points, ported from ActivitySeries.swift.
import type { ActivityStreams } from "../core/models";

export type SeriesKind = "power" | "heartRate" | "cadence" | "speed" | "elevation";
export const SERIES_KINDS: readonly SeriesKind[] = ["power", "heartRate", "cadence", "speed", "elevation"];
export const SERIES_INFO: Record<SeriesKind, { title: string; unit: string }> = {
  power: { title: "Power", unit: "W" },
  heartRate: { title: "Heart rate", unit: "bpm" },
  cadence: { title: "Cadence", unit: "rpm" },
  speed: { title: "Speed", unit: "km/h" },
  elevation: { title: "Elevation", unit: "m" },
};

export interface SeriesPoint {
  second: number;
  value: number;
}

export const SERIES_MAX_POINTS = 300;

/** The kinds this activity has a stream for, in chart order. */
export function seriesKinds(streams: ActivityStreams | undefined): SeriesKind[] {
  if (!streams) return [];
  return SERIES_KINDS.filter((k) => (seriesValues(k, streams)?.length ?? 0) > 0);
}

export function seriesPoints(kind: SeriesKind, streams: ActivityStreams, maxPoints = SERIES_MAX_POINTS): SeriesPoint[] {
  const values = seriesValues(kind, streams);
  if (!values || values.length !== streams.time.length || values.length === 0) return [];
  const bin = Math.max(1, Math.ceil(values.length / Math.max(maxPoints, 1)));
  const out: SeriesPoint[] = [];
  for (let start = 0; start < values.length; start += bin) {
    const end = Math.min(start + bin, values.length);
    let total = 0;
    for (let i = start; i < end; i++) total += values[i]!;
    out.push({ second: streams.time[start]!, value: total / (end - start) });
  }
  return out;
}

/** Average and highest of a stream, leaving out zeros for cadence (coasting) and missing heart rate. */
export function seriesSummary(kind: SeriesKind, streams: ActivityStreams): { average: number; max: number } | undefined {
  let values = seriesValues(kind, streams);
  if (!values || values.length === 0) return undefined;
  if (kind === "cadence" || kind === "heartRate") values = values.filter((v) => v > 0);
  if (values.length === 0) return undefined;
  let top = values[0]!;
  let total = 0;
  for (const v of values) {
    if (v > top) top = v;
    total += v;
  }
  return { average: total / values.length, max: top };
}

function seriesValues(kind: SeriesKind, s: ActivityStreams): number[] | undefined {
  switch (kind) {
    case "power":
      return s.power;
    case "heartRate":
      return s.heartRate;
    case "cadence":
      return s.cadence;
    case "elevation":
      return s.altitude;
    case "speed":
      return speed(s);
  }
}

/** km/h over the last few seconds from the distance stream, or from the GPS track when there's no distance. */
function speed(s: ActivityStreams): number[] | undefined {
  const distance = s.distance ?? cumulativeDistance(s.latlng);
  if (!distance || distance.length !== s.time.length || distance.length <= 1) return undefined;
  const span = 5;
  return distance.map((_, k) => {
    const from = Math.max(0, k - span);
    const seconds = s.time[k]! - s.time[from]!;
    return seconds > 0 ? (Math.max(0, distance[k]! - distance[from]!) / seconds) * 3.6 : 0;
  });
}

function cumulativeDistance(latlng: number[][] | undefined): number[] | undefined {
  if (!latlng || latlng.length <= 1 || !latlng.every((p) => p.length === 2)) return undefined;
  let total = 0;
  const out = [0];
  for (let k = 1; k < latlng.length; k++) {
    total += haversine(latlng[k - 1]!, latlng[k]!);
    out.push(total);
  }
  return out;
}

function haversine(a: number[], b: number[]): number {
  const r = 6_371_000.0;
  const lat1 = (a[0]! * Math.PI) / 180;
  const lat2 = (b[0]! * Math.PI) / 180;
  const dLat = lat2 - lat1;
  const dLon = ((b[1]! - a[1]!) * Math.PI) / 180;
  const h = Math.sin(dLat / 2) * Math.sin(dLat / 2) + Math.cos(lat1) * Math.cos(lat2) * Math.sin(dLon / 2) * Math.sin(dLon / 2);
  return 2 * r * Math.asin(Math.min(1, Math.sqrt(h)));
}
