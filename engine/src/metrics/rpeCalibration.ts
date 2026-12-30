// The rider's own session-RPE to TSS mapping, fitted from rated rides with power (spec/engine/strength-load.md),
// ported from RPECalibration.swift's fit; the mapping itself is in library/strength.ts.
import type { Activity } from "../core/models";
import { hasPower, isRideSport } from "../core/models";
import type { RPECalibration } from "../library/strength";

export const RPE_CALIBRATION = {
  ridesNeeded: 20,
  minimumMinutes: 20,
  scaleRange: [0.5, 1.5] as const,
  exponentRange: [1.0, 3.0] as const,
  minimumSpread: 0.01,
};
const R = RPE_CALIBRATION;
const clamp = (x: number, [lo, hi]: readonly [number, number]) => Math.min(Math.max(x, lo), hi);

/** ln(RPE/10) against ln(TSS per hour / 100). */
function point(ride: Activity): { x: number; y: number } | undefined {
  if (!isRideSport(ride.sport) || !hasPower(ride) || ride.sessionRPE === undefined || ride.tss === undefined || !(ride.tss > 0)) return undefined;
  const seconds = ride.movingSec ?? ride.durationSec;
  if (seconds < R.minimumMinutes * 60) return undefined;
  return { x: Math.log(Math.min(Math.max(ride.sessionRPE, 1), 10) / 10), y: Math.log(ride.tss / (seconds / 3600) / 100) };
}

/** Rides that count towards the fit: rated, with power and 20 minutes or more. */
export function ratedRides(activities: readonly Activity[]): number {
  return activities.filter((a) => point(a) !== undefined).length;
}

/** From rides with a session RPE and a power-based TSS of 20 minutes or more; undefined until there are 20. */
export function fitRPECalibration(activities: readonly Activity[]): RPECalibration | undefined {
  const points = activities.map(point).filter((p): p is { x: number; y: number } => p !== undefined);
  if (points.length < R.ridesNeeded) return undefined;
  const n = points.length;
  let sx = 0;
  for (const p of points) sx += p.x;
  let sy = 0;
  for (const p of points) sy += p.y;
  const meanX = sx / n;
  const meanY = sy / n;
  let spread = 0;
  for (const p of points) spread += Math.pow(p.x - meanX, 2);
  spread /= n;
  let covariance = 0;
  for (const p of points) covariance += (p.x - meanX) * (p.y - meanY);
  covariance /= n;
  const exponent = spread < R.minimumSpread ? 2 : clamp(covariance / spread, R.exponentRange);
  const scale = Math.exp(meanY - exponent * meanX);
  return { scale: clamp(scale, R.scaleRange), exponent, rides: n };
}
