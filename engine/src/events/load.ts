// What an event is expected to cost a rider: how long, how hard and the training load (EventLoad.swift).
import type { EngineContext } from "../core/context";
import { int, round } from "../core/swift";
import { durationMinutes, intensityFactor } from "../library/workout";
import { estimatedSeconds, estimatedSecondsTo, type RidePhysics, ridePhysics } from "./physics";
import { eventRoute, isSummitFinish, leaderWattsPerKg, type RideEvent } from "./rideEvent";
import { PACE_PARTNER_KG } from "./schedule";
import type { World, WorldRoute } from "./world";

export interface EventLoad {
  minutes: number;
  intensityFactor: number;
}

export const eventLoadTSS = (load: EventLoad): number => (load.minutes / 60) * load.intensityFactor * load.intensityFactor * 100;

/** Hard or long enough that the replan eases the next day ([Replanning]: IF ≥ 0.85 and ≥ 30 TSS, or ≥ 100 TSS). */
export function eventNeedsRecovery(load: EventLoad): boolean {
  const tss = eventLoadTSS(load);
  return tss >= 100 || (load.intensityFactor >= 0.85 && tss >= 30);
}

/** Races are high-intensity sessions: their NP sits at or above FTP for an hour or less. */
export const eventIsHighIntensity = (load: EventLoad): boolean => load.intensityFactor >= 0.9;

/** Race intensity factor by duration in minutes; linear between the points, flat beyond them. */
export const RACE_CURVE: readonly [number, number][] = [
  [20, 1.08],
  [30, 1.05],
  [60, 1.0],
  [150, 0.92],
  [240, 0.88],
];

export function raceIntensity(minutes: number): number {
  const first = RACE_CURVE[0]!;
  const last = RACE_CURVE[RACE_CURVE.length - 1]!;
  if (minutes <= first[0]) return first[1];
  if (minutes >= last[0]) return last[1];
  for (let k = 0; k + 1 < RACE_CURVE.length; k++) {
    const a = RACE_CURVE[k]!;
    const b = RACE_CURVE[k + 1]!;
    if (minutes <= b[0]) return a[1] + ((b[1] - a[1]) * (minutes - a[0])) / (b[0] - a[0]);
  }
  return last[1];
}

/** A race ridden solo at a steady power: its laps, or to a summit finish the laps before and the last to the top. */
function raceSeconds(event: RideEvent, route: WorldRoute, physics: RidePhysics, power: number): number {
  const lap = estimatedSeconds(physics, route, power);
  if (!isSummitFinish(event) || route.summitM === undefined) return lap * event.laps;
  return lap * (event.laps - 1) + estimatedSecondsTo(physics, route, power, route.summitM);
}

/** The load an event puts on a rider of `ftp` and `kg`; undefined without its route or an FTP. */
export function estimateEventLoad(ctx: EngineContext, world: World, event: RideEvent, ftp: number, kg: number): EventLoad | undefined {
  const route = eventRoute(world, event);
  if (!route || !(ftp > 0)) return undefined;
  if (event.kind === "groupWorkout") {
    const template = ctx.lib.template(event.workoutID ?? "");
    if (!template) return undefined;
    return { minutes: durationMinutes(template, "indoor"), intensityFactor: intensityFactor(template, "indoor") };
  }
  if (event.kind === "groupRide") {
    const leader = leaderWattsPerKg(event) ?? 2;
    const seconds = estimatedSeconds(ridePhysics(PACE_PARTNER_KG), route, leader * PACE_PARTNER_KG) * event.laps;
    return { minutes: int(round(seconds / 60)), intensityFactor: Math.min(1.2, (leader * kg) / ftp) };
  }
  const physics = ridePhysics(kg);
  let intensity = 1.0;
  let seconds = 0.0;
  for (let k = 0; k < 3; k++) {
    seconds = raceSeconds(event, route, physics, intensity * ftp);
    intensity = raceIntensity(seconds / 60);
  }
  return { minutes: int(round(seconds / 60)), intensityFactor: intensity };
}
