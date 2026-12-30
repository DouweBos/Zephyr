// Who rides and what: the rider's FTP, weight and threshold heart rate, and the workout a link carries
// (`?session=<planned session>` or `?workout=<library template>`).
import { useEffect } from "react";
import type { PlannedSession } from "../lib/engine";
import type { ServedWorkout } from "../lib/library";
import { sessionInfo, useCatalog } from "../stores/catalog";
import { findSession, usePlan } from "../stores/plan";
import { field, useProfile } from "../stores/profile";
import { useToday } from "../stores/views";

export interface RideWorkout {
  template: ServedWorkout;
  session?: PlannedSession;
  sessionId?: string;
}

/** The workout `query` carries, once the plan and catalog are in; `loading` until then. */
export function useRideWorkout(query: URLSearchParams): { loading: boolean; workout: RideWorkout | null } {
  const sessionId = query.get("session");
  const workoutId = query.get("workout");
  const library = useCatalog((s) => s.library);
  const plan = usePlan((s) => s.plan);
  const planError = usePlan((s) => s.error);
  useEffect(() => {
    if (sessionId && !usePlan.getState().plan) void usePlan.getState().load();
  }, [sessionId]);
  if (!sessionId && !workoutId) return { loading: false, workout: null };
  if (!library || (sessionId && !plan && !planError)) return { loading: true, workout: null };
  if (sessionId) {
    const found = findSession(plan, sessionId);
    const info = found ? sessionInfo(library, found.session) : null;
    if (!found || !info?.template) return { loading: false, workout: null };
    return { loading: false, workout: { template: info.template, session: found.session, sessionId: found.id } };
  }
  const template = library.template(workoutId!);
  return { loading: false, workout: template ? { template } : null };
}

/** The rider's numbers for the ride; `ready` once Today has said the FTP the plan trains with. */
export function useRider(): { ready: boolean; ftp: number; kg: number; thresholdHR: number } {
  const ftp = useToday((s) => s.data?.ftp);
  const failed = useToday((s) => s.error !== null);
  const profile = useProfile((s) => s.profile);
  useEffect(() => {
    if (!useToday.getState().data && !useToday.getState().loading) void useToday.getState().load();
  }, []);
  return {
    ready: ftp !== undefined || failed,
    ftp: ftp ?? field<number | undefined>(profile, "ftpOverride", undefined) ?? 200,
    kg: field<number>(profile, "weightKg", 72),
    thresholdHR: field<number>(profile, "thresholdHeartRate", 0),
  };
}

/** The query that carries a workout on to the ride. */
export function workoutQuery(query: URLSearchParams): string {
  const out = new URLSearchParams();
  for (const key of ["session", "workout", "trainer", "webgl"]) {
    const v = query.get(key);
    if (v) out.set(key, v);
  }
  const s = out.toString();
  return s ? `?${s}` : "";
}
