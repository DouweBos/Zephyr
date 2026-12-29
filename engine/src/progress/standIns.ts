// Stand-ins for Replanner's verdict and needsRecovery and Periodization's cycle length until engine/src/planning lands;
// reconcile with planning/replanner.ts and planning/periodization.ts then (same names, same rules).
import type { Activity, PlannedSession } from "../core/models";

export type ProgressVerdict = "asPlanned" | "overdone" | "cutShort";

export const PROGRESS_CYCLE_LENGTH = 4;
const OVERDONE_SHARE = 1.5;
const CUT_SHORT_SHARE = 0.5;

export function rideNeedsRecovery(activity: Activity): boolean {
  const tss = activity.tss;
  if (activity.strength !== undefined || tss === undefined || !(tss > 0)) return false;
  const hours = (activity.movingSec ?? activity.durationSec) / 3600;
  const intensity = hours > 0 ? Math.sqrt(tss / hours / 100) : 0;
  return tss >= 100 || (intensity >= 0.85 && tss >= 30);
}

function overdoneReference(session: PlannedSession): number {
  const swap = session.swap;
  if (!swap || swap.kind !== "custom") return session.plannedTSS;
  return Math.min(session.plannedTSS, swap.originalTSS);
}

export function rideVerdict(activity: Activity, session: PlannedSession): ProgressVerdict {
  const tss = activity.sessionTSS ?? activity.tss ?? 0;
  if (tss >= overdoneReference(session) * OVERDONE_SHARE && rideNeedsRecovery(activity)) return "overdone";
  if (activity.eventResult?.kind === "race" && !session.isKey && rideNeedsRecovery(activity)) return "overdone";
  if (session.isKey && tss < session.plannedTSS * CUT_SHORT_SHARE) return "cutShort";
  return "asPlanned";
}
