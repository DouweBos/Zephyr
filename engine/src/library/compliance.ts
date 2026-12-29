// How closely a ride followed its workout, as saved on its activity (WorkoutCompliance.swift). Scoring a ride second by
// second stays in the apps (ComplianceTracker, during the ride); the engine reads the saved record.

export interface ComplianceInterval {
  index: number;
  seconds: number;
  averageWatts: number;
  targetWatts: number;
  allOut: boolean;
}

export interface WorkoutCompliance {
  intervals: ComplianceInterval[];
  loadRatio?: number;
  plannedTSS?: number;
  actualTSS?: number;
  /** Seconds per power zone, keys "1"–"7". */
  timeInZone: Record<string, number>;
}

/** An interval is hit when its average lands within 10% of its target. */
export const COMPLIANCE_BAND: readonly [number, number] = [0.9, 1.1];
/** Load within 80–120% of plan reads as done as planned. */
export const LOAD_BAND: readonly [number, number] = [0.8, 1.2];
export const COMPLIANCE_MINIMUM_SEC = 30;

export const inBand = (band: readonly [number, number], x: number): boolean => x >= band[0] && x <= band[1];

export const intervalRatio = (i: ComplianceInterval): number => (i.targetWatts > 0 ? i.averageWatts / i.targetWatts : 0);

export function intervalIsHit(i: ComplianceInterval): boolean {
  const ratio = intervalRatio(i);
  return i.allOut ? ratio >= COMPLIANCE_BAND[0] : inBand(COMPLIANCE_BAND, ratio);
}

export function intervalScore(i: ComplianceInterval): number {
  const ratio = intervalRatio(i);
  if (!(ratio > 0)) return 0;
  return i.allOut ? Math.min(1, ratio / COMPLIANCE_BAND[0]) : Math.min(ratio, 1 / ratio);
}

/** Each work interval's score weighted by its seconds; undefined without work intervals. */
export function complianceScore(c: WorkoutCompliance): number | undefined {
  let seconds = 0;
  for (const i of c.intervals) seconds += i.seconds;
  if (seconds <= 0) return undefined;
  let total = 0;
  for (const i of c.intervals) total += intervalScore(i) * i.seconds;
  return total / seconds;
}

export function complianceHits(c: WorkoutCompliance): number {
  return c.intervals.filter(intervalIsHit).length;
}

export function isLoadAsPlanned(c: WorkoutCompliance): boolean {
  return c.loadRatio === undefined ? true : inBand(LOAD_BAND, c.loadRatio);
}
