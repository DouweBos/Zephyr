// Which of Aeolia's routes a Zephyr ride rode, and from where, judged from its distance and altitude streams: the ride
// engine records the route's own height at each metre, so the profile pins the route and the start on it.
import type { ActivityStreams } from "../core/models";
import type { World, WorldRoute } from "../events/world";

/** A route's segment in route metres from its start, as world.json carries it. */
export interface RouteSegment {
  id: string;
  name: string;
  kind: string;
  startM: number;
  endM: number;
}

/** What judging reads of a route beyond what the plan side reads (written into world.json from the level). */
export type JudgedRoute = WorldRoute & { isLoop?: boolean; segments?: RouteSegment[] };

/** Where the ride was on its route: the route, the metre it started at and how far it went. */
export interface RouteRide {
  route: JudgedRoute;
  startM: number;
  riddenM: number;
}

/** Grades are one every 100 m, the height between them read linearly. */
export const GRADE_STEP_M = 100;
/** Heights are compared every so many ridden metres. */
export const SAMPLE_STEP_M = 50;
/** Starts are tried this far apart along the route. */
export const START_STEP_M = 25;
/** Root-mean-square height error within which a ride matches a route (FIT keeps heights to 0.2 m). */
export const MATCH_TOLERANCE_M = 2.5;
/** Shorter rides don't say enough about their route to judge it. */
export const MINIMUM_RIDDEN_M = 300;

// Every route world.json carries is a loop, so one without the flag is taken as one.
export const isLoopRoute = (r: JudgedRoute): boolean => r.isLoop ?? true;

const heights = new WeakMap<JudgedRoute, { at: number[]; height: number[] }>();

/** Heights every 100 m from the start (0 there), and the route's end; a loop ends where it began. */
export function routeHeights(route: JudgedRoute): { at: number[]; height: number[] } {
  const known = heights.get(route);
  if (known) return known;
  const at = [0];
  const height = [0];
  const n = route.grades.length;
  for (let k = 0; k < n; k++) {
    const next = Math.min((k + 1) * GRADE_STEP_M, route.lengthM);
    if (isLoopRoute(route) && next >= route.lengthM) break;
    at.push(next);
    height.push(height[k]! + route.grades[k]! * (next - k * GRADE_STEP_M));
  }
  if (isLoopRoute(route)) {
    at.push(route.lengthM);
    height.push(0);
  }
  heights.set(route, { at, height });
  return { at, height };
}

/** The height `m` metres along, wrapped round a loop and held at a point-to-point's ends. */
export function heightAt(profile: { at: number[]; height: number[] }, lengthM: number, loop: boolean, m: number): number {
  const { at, height } = profile;
  const d = loop ? ((m % lengthM) + lengthM) % lengthM : Math.min(Math.max(m, 0), lengthM);
  let lo = 0;
  let hi = at.length - 1;
  while (hi - lo > 1) {
    const mid = (lo + hi) >> 1;
    if (at[mid]! <= d) lo = mid;
    else hi = mid;
  }
  const span = at[hi]! - at[lo]!;
  return span > 0 ? height[lo]! + ((height[hi]! - height[lo]!) * (d - at[lo]!)) / span : height[lo]!;
}

/** The ride's (ridden metres, height) every SAMPLE_STEP_M, from its first distance; undefined without both streams. */
export function rideSamples(streams: ActivityStreams | undefined): { d: number[]; h: number[] } | undefined {
  const distance = streams?.distance;
  const altitude = streams?.altitude;
  if (!distance || !altitude || distance.length !== altitude.length || distance.length < 2) return undefined;
  const first = distance[0]!;
  const d: number[] = [];
  const h: number[] = [];
  let next = 0;
  for (let k = 0; k < distance.length; k++) {
    const ridden = distance[k]! - first;
    if (!Number.isFinite(ridden) || !Number.isFinite(altitude[k]!) || ridden < next) continue;
    d.push(ridden);
    h.push(altitude[k]!);
    next = ridden + SAMPLE_STEP_M;
  }
  const last = distance.length - 1;
  const end = distance[last]! - first;
  if (end > (d.at(-1) ?? 0) && Number.isFinite(altitude[last]!)) {
    d.push(end);
    h.push(altitude[last]!);
  }
  return { d, h };
}

/** RMS height error of the ride laid on the route from `startM`, its absolute height fitted; Infinity off the route. */
export function matchError(route: JudgedRoute, samples: { d: number[]; h: number[] }, startM: number): number {
  const profile = routeHeights(route);
  const loop = isLoopRoute(route);
  const riddenM = samples.d.at(-1) ?? 0;
  if (!loop && (startM < 0 || startM + riddenM > route.lengthM + SAMPLE_STEP_M)) return Infinity;
  const diff = samples.d.map((d, k) => samples.h[k]! - heightAt(profile, route.lengthM, loop, startM + d));
  const mean = diff.reduce((a, b) => a + b, 0) / diff.length;
  return Math.sqrt(diff.reduce((a, b) => a + (b - mean) * (b - mean), 0) / diff.length);
}

/**
 * The ride on the route it says it rode, from the start it says (or, failing that, the start that fits best), when its
 * heights follow that route's; undefined when they don't, so a claimed route the ride never rode earns nothing.
 */
export function judgeRoute(
  world: World,
  routeID: string | undefined,
  claimedStartM: number | undefined,
  streams: ActivityStreams | undefined,
): RouteRide | undefined {
  const route = world.routes.find((r) => r.id === routeID) as JudgedRoute | undefined;
  const samples = rideSamples(streams);
  if (!route || !samples) return undefined;
  const riddenM = samples.d.at(-1) ?? 0;
  if (riddenM < MINIMUM_RIDDEN_M) return undefined;
  const loop = isLoopRoute(route);
  const claimed = loop ? (((claimedStartM ?? 0) % route.lengthM) + route.lengthM) % route.lengthM : (claimedStartM ?? 0);
  if (matchError(route, samples, claimed) <= MATCH_TOLERANCE_M) return { route, startM: claimed, riddenM };
  const last = loop ? route.lengthM - START_STEP_M : Math.max(0, route.lengthM - riddenM);
  let best = { startM: 0, error: Infinity };
  for (let s = 0; s <= last; s += START_STEP_M) {
    const error = matchError(route, samples, s);
    if (error < best.error) best = { startM: s, error };
  }
  return best.error <= MATCH_TOLERANCE_M ? { route, startM: best.startM, riddenM } : undefined;
}
