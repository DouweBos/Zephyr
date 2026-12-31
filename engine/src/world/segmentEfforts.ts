// A steady effort over one of Aeolia's segments, worked out from its road: the time and trace (seconds at each
// hundredth of the way) of riding it all out at a power, from the steady speed on each stretch. What the island's
// riders' times on a segment and the mock's seeded bests are made of (spec/composites/segment-ghost.md).
import { GRAVITY, type RidePhysics, ridePhysics } from "../events/physics";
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
    t += step / Math.max(1, quickSpeed(physics, watts, gradeAt(c, (k + 0.5) * step)));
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

/** `steadySpeed`'s answer by Newton's method, a few steps instead of sixty halvings: boards time thousands of stretches. */
export function quickSpeed(p: RidePhysics, power: number, grade: number): number {
  const angle = Math.atan(grade);
  const a = (p.riderKg + p.bikeKg) * GRAVITY * (p.crr * Math.cos(angle) + Math.sin(angle));
  const b = 0.5 * p.airDensity * p.cda;
  const wheel = Math.max(0, power) * p.drivetrainEfficiency;
  // From above the largest root, where b·v³ + a·v − wheel rises steadily.
  let v = Math.max(Math.cbrt(wheel / b), Math.sqrt(Math.max(0, -a) / b)) + 2;
  for (let k = 0; k < 8; k++) v -= (b * v * v * v + a * v - wheel) / (3 * b * v * v + a);
  return v;
}

/** Riding the segment at a steady `watts`: its time alone, a stretch of road at a time (cheaper than the trace). */
export function steadySeconds(c: SegmentCourse, watts: number, kg: number): number {
  const physics = ridePhysics(kg);
  let t = 0;
  for (let m = 0; m < c.lengthM; ) {
    const next = Math.min(c.lengthM, (Math.floor((c.startM + m) / 100) + 1) * 100 - c.startM);
    t += (next - m) / Math.max(1, quickSpeed(physics, watts, gradeAt(c, m)));
    m = next;
  }
  return t;
}

/** The time of riding the segment all out with an FTP of `ftp` watts. */
export function allOutSeconds(c: SegmentCourse, ftp: number, kg: number): number {
  let seconds = steadySeconds(c, ftp, kg);
  for (let i = 0; i < 2; i++) seconds = steadySeconds(c, ftp * allOutFactor(seconds), kg);
  return seconds;
}
