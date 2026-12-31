// A rider's progress on a community challenge, awarded by the backend from their uploaded rides (challenges.ts).
import { type Activity, isRideSport } from "../core/models";
import { ROUTE_COMPLETION_SHARE } from "../progress/progression";
import type { Challenge } from "./challenges";

export interface ChallengeProgress {
  value: number;
  /** When the ride that met the target started; only for a rider who joined. */
  completedAt?: string;
  /** A Climb of the Week's fastest ascent this week, seconds. */
  bestSeconds?: number;
}

/**
 * The rider's progress on `challenge` from their rides in its window: kilometres ridden, full laps of the route, or
 * ascents of the climb. `routeLengthM` is the route's lap, for a Route of the Week.
 */
export function challengeProgress(challenge: Challenge, activities: readonly Activity[], joined: boolean, routeLengthM = 0): ChallengeProgress {
  const from = Date.parse(challenge.starts), to = Date.parse(challenge.ends);
  const rides = activities
    .filter((a) => isRideSport(a.sport) && Date.parse(a.startDate) >= from && Date.parse(a.startDate) < to)
    .sort((a, b) => Date.parse(a.startDate) - Date.parse(b.startDate));
  let value = 0;
  let completedAt: string | undefined;
  let bestSeconds: number | undefined;
  for (const ride of rides) {
    if (challenge.kind === "distance") value += (ride.distanceM ?? 0) / 1000;
    else if (challenge.kind === "route") {
      if (ride.routeID === challenge.routeID && (ride.distanceM ?? 0) >= routeLengthM * ROUTE_COMPLETION_SHARE) value += 1;
    } else {
      for (const effort of (ride.segmentEfforts ?? []) as { segmentID?: string; seconds?: number }[]) {
        if (effort.segmentID !== challenge.segmentID) continue;
        value += 1;
        if (effort.seconds !== undefined) bestSeconds = Math.min(bestSeconds ?? Infinity, effort.seconds);
      }
    }
    if (completedAt === undefined && value >= challenge.target) completedAt = ride.startDate;
  }
  const out: ChallengeProgress = { value: Math.round(value * 10) / 10 };
  if (joined && completedAt) out.completedAt = completedAt;
  if (bestSeconds !== undefined) out.bestSeconds = Math.round(bestSeconds);
  return out;
}
