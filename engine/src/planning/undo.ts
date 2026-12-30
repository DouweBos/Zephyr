// Undo by revision: puts back what one change touched, as it was before it, without rolling back later changes.
import type { EngineContext } from "../core/context";
import type { PlannedSession, TrainingPlan } from "../core/models";
import { clone, sortByDate, weekContaining } from "./plan";

/** Why an undo can't be made: a later change touched the same sessions, or nothing changed. */
export class UndoRefusal extends Error {}

function sessionsById(plan: TrainingPlan): Map<string, PlannedSession> {
  return new Map(plan.weeks.flatMap((w) => w.sessions.map((s) => [s.id, s] as const)));
}

/**
 * The plan with the change from `before` to `after` reversed. When `current` is still `after`, it is `before` itself;
 * otherwise each session the change added, removed or edited goes back, provided nothing since has touched it.
 */
export function undoChange(ctx: EngineContext, current: TrainingPlan, before: TrainingPlan, after: TrainingPlan): TrainingPlan {
  const was = sessionsById(before);
  const made = sessionsById(after);
  const now = sessionsById(current);
  const touched = [...new Set([...was.keys(), ...made.keys()])].filter((id) => JSON.stringify(was.get(id)) !== JSON.stringify(made.get(id)));
  if (touched.length === 0) throw new UndoRefusal("That change didn't touch any sessions.");
  if (touched.some((id) => JSON.stringify(now.get(id)) !== JSON.stringify(made.get(id)))) {
    throw new UndoRefusal("Your plan has changed since, so that can't be undone now.");
  }
  if (JSON.stringify(current.weeks) === JSON.stringify(after.weeks)) return { ...clone(before), updatedAt: ctx.now };
  const next = clone(current);
  const gone = new Set(touched);
  for (const week of next.weeks) week.sessions = week.sessions.filter((s) => !gone.has(s.id));
  for (const id of touched) {
    const old = was.get(id);
    if (!old) continue;
    const week = weekContaining(ctx, next, old.date);
    if (!week) throw new UndoRefusal("That change is in a week no longer in your plan.");
    week.sessions.push(clone(old));
    sortByDate(week.sessions, (s) => s.date);
  }
  return { ...next, updatedAt: ctx.now };
}
