// Watts to speed on a road (RidePhysics.swift's steady state), and how long a route takes at a steady power: what an
// event's laps and load are worked out on. The ride's own physics, with inertia and drafting, stays Swift.
import type { WorldRoute } from "./world";

export interface RidePhysics {
  riderKg: number;
  bikeKg: number;
  cda: number;
  crr: number;
  vibration: number;
  drivetrainEfficiency: number;
  airDensity: number;
}

export const GRAVITY = 9.80665;
const VIBRATION_REFERENCE_SPEED = 27.5 / 3.6;

export function ridePhysics(riderKg: number): RidePhysics {
  return { riderKg, bikeKg: 8.0, cda: 0.32, crr: 0.004, vibration: 0, drivetrainEfficiency: 0.975, airDensity: 1.225 };
}

export function resistance(p: RidePhysics, speed: number, grade: number, draft = 0): number {
  const mass = p.riderKg + p.bikeKg;
  const angle = Math.atan(grade);
  const rolling = mass * GRAVITY * p.crr * Math.cos(angle);
  const climbing = mass * GRAVITY * Math.sin(angle);
  const drag = 0.5 * p.airDensity * p.cda * (1 - draft) * speed * Math.abs(speed);
  const shaking = (mass * GRAVITY * p.vibration * speed) / VIBRATION_REFERENCE_SPEED;
  return rolling + climbing + drag + shaking;
}

/** The speed (m/s) a steady power holds on a grade, by bisection. */
export function steadySpeed(p: RidePhysics, power: number, grade: number, draft = 0): number {
  const wheel = Math.max(0, power) * p.drivetrainEfficiency;
  let low = 0.0;
  let high = 40.0;
  // Downhill with no power still rolls: find where gravity balances drag and rolling.
  if (resistance(p, 0.01, grade, draft) < 0) low = 0.01;
  for (let k = 0; k < 60; k++) {
    const mid = (low + high) / 2;
    if (resistance(p, mid, grade, draft) * mid < wheel) low = mid;
    else high = mid;
  }
  return (low + high) / 2;
}

/** A lap at a steady power, from the steady speed on each 100 m. */
export function estimatedSeconds(p: RidePhysics, route: WorldRoute, power: number): number {
  return remembered(route, p, power, route.lengthM, () => {
    let total = 0;
    for (let k = 0; k * 100 < route.lengthM; k++) total += 100 / Math.max(1, steadySpeed(p, power, route.grades[k]!));
    return total;
  });
}

/** The first `metres` of a lap at a steady power. */
export function estimatedSecondsTo(p: RidePhysics, route: WorldRoute, power: number, metres: number): number {
  return remembered(route, p, power, metres, () => {
    let total = 0;
    for (let k = 0; k * 100 < metres; k++) {
      const distance = k * 100;
      total += Math.min(100, metres - distance) / Math.max(1, steadySpeed(p, power, route.grades[k]!));
    }
    return total;
  });
}

// A day's events ask the same laps again and again, each a bisection on every 100 m: kept per route, a few hundred each.
const laps = new WeakMap<WorldRoute, Map<string, number>>();

function remembered(route: WorldRoute, p: RidePhysics, power: number, metres: number, work: () => number): number {
  const key = [p.riderKg, p.bikeKg, p.cda, p.crr, p.vibration, p.drivetrainEfficiency, p.airDensity, power, metres].join(",");
  let known = laps.get(route);
  if (!known) laps.set(route, (known = new Map()));
  const hit = known.get(key);
  if (hit !== undefined) return hit;
  if (known.size >= 512) known.clear();
  const seconds = work();
  known.set(key, seconds);
  return seconds;
}
