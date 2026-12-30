// The server's verdict on an uploaded ride (spec/composites/backend.md, spec/engine/progression.md): compliance, the
// session's load, the route ridden and its segment efforts are worked out here from the ride's streams and the plan,
// and whatever the device said of them is dropped. The device's event result is kept only as provisional.
import type { EventResultRecord } from "../core/models";
import { type Activity, isRideSport, type PlannedSession, type RideVariant, type WorkoutTemplate } from "../core/models";
import type { EngineContext } from "../core/context";
import { aeolia, type World } from "../events/world";
import type { WorkoutCompliance } from "../library/compliance";
import { perSecond, resolvedIntervals, scoreFrom, workoutTargets } from "../library/importedCompliance";
import { normalizedPower, powerTSS } from "../metrics/load";
import { judgeRoute } from "./route";
import { judgeSegments } from "./segments";

/** Figures only the server decides: whatever a device sends under these keys is replaced or dropped. */
export const JUDGED_FIGURES = ["compliance", "sessionTSS", "segmentEfforts"] as const;

/** An event result the server stands behind; a device's own result is provisional and earns nothing. */
export function officialEventResult(a: Activity): EventResultRecord | undefined {
  return a.eventResult && a.eventResult.provisional !== true ? a.eventResult : undefined;
}

export interface JudgeInputs {
  /** The planned session the ride says it rode, as the server's plan holds it. */
  session?: PlannedSession;
  ftp: number;
  world?: World;
  /** The copy already stored under the ride's id: an official event result on it stays. */
  stored?: Activity;
}

/** Where the workout ran in the ride: from a lap start (a workout begun mid-ride marks one), for its planned length. */
export interface WorkoutPart {
  startSec: number;
  endSec: number;
}

/** Mean squared error between power and target over the seconds ridden from `start`, so a workout ended early by the
 * ride's end isn't pulled to an earlier start. */
function riddenError(power: readonly number[], targets: readonly (number | null)[], start: number): number {
  let sum = 0;
  let n = 0;
  for (let k = 0; k < targets.length && start + k < power.length; k++) {
    const t = targets[k];
    if (t === null || t === undefined) continue;
    sum += (power[start + k]! - t) ** 2;
    n += 1;
  }
  return n > 0 ? sum / n : Infinity;
}

/** The lap start the workout's targets fit best from; laps are where the ride engine marks a workout starting. */
export function workoutPart(power: readonly number[], targets: readonly (number | null)[], lapStarts: readonly number[]): WorkoutPart {
  const candidates = [...new Set([0, ...lapStarts])].filter((s) => s >= 0 && s < power.length);
  let start = 0;
  let best = Infinity;
  for (const s of candidates) {
    const e = riddenError(power, targets, s);
    if (e < best) [start, best] = [s, e];
  }
  return { startSec: start, endSec: Math.min(power.length, start + targets.length) };
}

function rideTemplate(ctx: EngineContext, activity: Activity, session: PlannedSession | undefined): WorkoutTemplate | undefined {
  if (session && "ride" in session.kind) return ctx.lib.template(session.kind.ride.templateID);
  return activity.workoutID === undefined ? undefined : ctx.lib.template(activity.workoutID);
}

/** The workout part's compliance (for a planned session) and its load when the ride went on round it. */
function judgeWorkout(ctx: EngineContext, activity: Activity, inputs: JudgeInputs): { compliance?: WorkoutCompliance; sessionTSS?: number } {
  const { session, ftp } = inputs;
  if (activity.workoutID === undefined || !(ftp > 0) || !activity.streams) return {};
  const template = rideTemplate(ctx, activity, session);
  const power = perSecond(activity.streams);
  if (!template || !power || power.length === 0) return {};
  // Zephyr Ride rides a workout's indoor steps; elsewhere the session's own variant.
  const variant: RideVariant =
    activity.source === "zephyr" || !session || !("ride" in session.kind) ? "indoor" : session.kind.ride.variant;
  const intervals = resolvedIntervals(template, ftp, variant);
  const targets = workoutTargets(intervals);
  if (targets.length === 0) return {};
  const part = workoutPart(power, targets, activity.laps.map((l) => l.startSec));
  const out: { compliance?: WorkoutCompliance; sessionTSS?: number } = {};
  if (part.endSec - part.startSec < power.length) {
    const window = power.slice(part.startSec, part.endSec);
    const np = normalizedPower(window);
    if (np !== undefined) out.sessionTSS = powerTSS(window.length, np, ftp);
  }
  if (session && "ride" in session.kind) out.compliance = scoreFrom(power, intervals, part.startSec, ftp, session.plannedTSS);
  return out;
}

/** The ride as the server judges it, from its streams and the plan; the device's verdicts are gone. */
export function judgeRide(ctx: EngineContext, activity: Activity, inputs: JudgeInputs): Activity {
  const out: Activity = { ...activity };
  for (const key of JUDGED_FIGURES) delete out[key];
  const official = inputs.stored && officialEventResult(inputs.stored);
  if (official) out.eventResult = official;
  else if (activity.eventResult) out.eventResult = { ...activity.eventResult, provisional: true };
  if (!isRideSport(activity.sport)) return out;

  const { compliance, sessionTSS } = judgeWorkout(ctx, activity, inputs);
  if (compliance) out.compliance = compliance;
  if (sessionTSS !== undefined) out.sessionTSS = sessionTSS;

  if (activity.routeID === undefined) return out;
  const ride = judgeRoute(inputs.world ?? aeolia, activity.routeID, activity.routeStartM, activity.streams);
  if (!ride || !activity.streams) {
    delete out.routeID;
    delete out.routeStartM;
    return out;
  }
  out.routeStartM = ride.startM;
  out.distanceM = Math.min(activity.distanceM ?? ride.riddenM, ride.riddenM);
  const erg = new Set(
    ((activity.segmentEfforts ?? []) as { segmentID?: string; erg?: boolean }[]).filter((e) => e.erg === true).map((e) => e.segmentID!),
  );
  const efforts = judgeSegments(ride, activity.streams, erg);
  if (efforts.length > 0) out.segmentEfforts = efforts;
  return out;
}
