// A steady effort over one of Aeolia's segments, worked out from its road: the time and trace (seconds at each
// hundredth of the way) of riding it all out at a power, from the steady speed on each stretch. What the island's
// riders' times on a segment and the mock's seeded bests are made of (spec/composites/segment-ghost.md).
import { ridePhysics, steadySpeed } from "../events/physics";
import { aeolia, type World, type WorldRoute } from "../events/world";
import { TRACE_POINTS } from "../ride/segments";

/** A segment on the first route that rides it: where along that route it runs. */
export interface SegmentCourse {
  segmentID: string;
  name: string;
  kind: string;
  route: WorldRoute;
  startM: number;
  lengthM: number;
}

export function segmentCourse(id: string, world: World = aeolia): SegmentCourse | undefined {
  for (const route of world.routes) {
    const s = route.segments.find((x) => x.id === id);
    if (s && s.endM > s.startM) return { segmentID: id, name: s.name, kind: s.kind, route, startM: s.startM, lengthM: s.endM - s.startM };
  }
  return undefined;
}

/** The route's smoothed grade `m` metres into the segment, from its 100 m steps, round a loop. */
function gradeAt(c: SegmentCourse, m: number): number {
  const { grades } = c.route;
  if (grades.length === 0) return 0;
  const k = Math.floor((c.startM + m) / 100);
  return grades[((k % grades.length) + grades.length) % grades.length]!;
}

/** Riding the segment at a steady `watts`: its time and trace. */
export function steadyEffort(c: SegmentCourse, watts: number, kg: number): { seconds: number; trace: number[] } {
  const physics = ridePhysics(kg);
  const step = c.lengthM / (TRACE_POINTS - 1);
  const trace = [0];
  let t = 0;
  for (let k = 0; k < TRACE_POINTS - 1; k++) {
    t += step / Math.max(1, steadySpeed(physics, watts, gradeAt(c, (k + 0.5) * step)));
    trace.push(t);
  }
  return { seconds: t, trace };
}

/** The share of FTP an all-out effort of `seconds` holds: about twice it for a sprint, FTP itself for an hour. */
export function allOutFactor(seconds: number): number {
  return Math.min(2, Math.max(1, Math.pow(3600 / Math.max(seconds, 1), 0.1)));
}

/** Riding the segment all out with an FTP of `ftp` watts: the power held for its length, its time and trace. */
export function segmentAllOut(c: SegmentCourse, ftp: number, kg: number): { watts: number; seconds: number; trace: number[] } {
  let watts = ftp;
  let effort = steadyEffort(c, watts, kg);
  for (let i = 0; i < 3; i++) {
    watts = ftp * allOutFactor(effort.seconds);
    effort = steadyEffort(c, watts, kg);
  }
  return { watts, ...effort };
}
