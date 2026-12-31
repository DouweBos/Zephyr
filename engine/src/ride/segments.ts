// A ride's segment efforts, timed from its own distance stream over the segments of the route it rode
// (spec/engine/progression.md): a pass counts from where the ride crossed the segment's start to where it crossed its end.
import type { ActivityStreams } from "../core/models";
import { isLoopRoute, type RouteRide } from "./route";

/** One pass of a segment, in the shape the apps' SegmentEffort decodes. */
export interface JudgedEffort {
  segmentID: string;
  name: string;
  kind: string;
  lengthM: number;
  seconds: number;
  startSec: number;
  avgPower?: number;
  /** ERG held a workout's target for some of it; the server can't tell, so it keeps what the device said. */
  erg: boolean;
  /** Seconds elapsed at each tenth of the way, 0 first and `seconds` last. */
  splits: number[];
  field: unknown[];
  /** Seconds elapsed at each hundredth of the way, for the ghost; the backend keeps it with the rider's best, not the ride. */
  trace?: number[];
}

/** Hundredths in an effort's trace, 0 included. */
export const TRACE_POINTS = 101;

/** The ride's time when it had ridden `m` metres, read between its samples; undefined outside the ride. */
export function timeAtDistance(time: readonly number[], distance: readonly number[], m: number): number | undefined {
  const first = distance[0]!;
  if (m < 0 || m > distance.at(-1)! - first) return undefined;
  let lo = 0;
  let hi = distance.length - 1;
  while (hi - lo > 1) {
    const mid = (lo + hi) >> 1;
    if (distance[mid]! - first < m) lo = mid;
    else hi = mid;
  }
  const d0 = distance[lo]! - first;
  const d1 = distance[hi]! - first;
  if (m <= d0) return time[lo]!;
  return d1 > d0 ? time[lo]! + ((time[hi]! - time[lo]!) * (m - d0)) / (d1 - d0) : time[hi]!;
}

function averagePower(streams: ActivityStreams, from: number, to: number): number | undefined {
  const { time, power } = streams;
  if (!power || power.length !== time.length) return undefined;
  let sum = 0;
  let n = 0;
  for (let k = 0; k < time.length; k++) {
    if (time[k]! < from || time[k]! >= to) continue;
    sum += power[k]!;
    n += 1;
  }
  return n > 0 ? sum / n : undefined;
}

/** Every whole pass of the route's segments, in ride order; one begun before the ride started doesn't count. */
export function judgeSegments(ride: RouteRide, streams: ActivityStreams, ergSegments: ReadonlySet<string> = new Set()): JudgedEffort[] {
  const { time, distance } = streams;
  if (!distance || distance.length !== time.length || distance.length < 2) return [];
  const { route, startM, riddenM } = ride;
  const laps = isLoopRoute(route) ? Math.ceil((startM + riddenM) / route.lengthM) + 1 : 1;
  const efforts: JudgedEffort[] = [];
  for (const segment of route.segments) {
    if (!(segment.endM > segment.startM)) continue;
    for (let lap = 0; lap < laps; lap++) {
      const from = segment.startM + lap * route.lengthM - startM;
      const to = segment.endM + lap * route.lengthM - startM;
      const start = timeAtDistance(time, distance, from);
      const end = timeAtDistance(time, distance, to);
      if (start === undefined || end === undefined || !(end > start)) continue;
      const length = to - from;
      const at = (share: number) => (timeAtDistance(time, distance, from + length * share) ?? end) - start;
      const splits = Array.from({ length: 11 }, (_, k) => at(k / 10));
      const trace = Array.from({ length: TRACE_POINTS }, (_, k) => at(k / (TRACE_POINTS - 1)));
      const effort: JudgedEffort = {
        segmentID: segment.id,
        name: segment.name,
        kind: segment.kind,
        lengthM: length,
        seconds: end - start,
        startSec: start - time[0]!,
        erg: ergSegments.has(segment.id),
        splits,
        field: [],
        trace,
      };
      const watts = averagePower(streams, start, end);
      if (watts !== undefined) effort.avgPower = watts;
      efforts.push(effort);
    }
  }
  return efforts.sort((a, b) => a.startSec - b.startSec);
}
