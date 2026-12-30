// A plan on this device and another in the account, met at a first sync (PlanChoice.swift): the rider keeps one.
import type { Instant } from "../core/calendar";
import type { TrainingPlan } from "../core/models";

/** JSON with sorted keys, so records equal as Swift structs compare equal whatever their key order. */
function canonical(value: unknown): string {
  return JSON.stringify(value, (_, v) =>
    v && typeof v === "object" && !Array.isArray(v) ? Object.fromEntries(Object.entries(v).sort(([a], [b]) => (a < b ? -1 : 1))) : v,
  );
}

const hasSessions = (plan: TrainingPlan) => plan.weeks.some((w) => w.sessions.length > 0);

/** Whether to ask: both hold sessions and their weeks differ. `remote` is the account's newest live plan record. */
export function planChoiceNeeded(local: TrainingPlan | undefined, remote: TrainingPlan | undefined): boolean {
  if (!local || !hasSessions(local) || !remote || !hasSessions(remote)) return false;
  return canonical(local.weeks) !== canonical(remote.weeks);
}

/** "4 weeks from 28 Dec, 18 sessions" for each side of the question. */
export function planSummary(plan: TrainingPlan): { weeks: number; sessions: number; from?: Instant } {
  let sessions = 0;
  for (const w of plan.weeks) sessions += w.sessions.length;
  const starts = plan.weeks.map((w) => w.start).sort();
  return starts.length > 0 ? { weeks: plan.weeks.length, sessions, from: starts[0] } : { weeks: plan.weeks.length, sessions };
}
