// Other workouts that would do the same job today, for "another workout like this" (WorkoutSuggester.swift).
import type { EngineContext } from "../core/context";
import type { RideVariant, WorkoutTemplate } from "../core/models";
import { sortedBy } from "../core/swift";
import { durationMinutes } from "../library/workout";

/** One length per workout in the same category, closest to `minutes` that fits it, nearest first. Tests never swap. */
export function alternatives(ctx: EngineContext, template: WorkoutTemplate, minutes: number, variant: RideVariant): WorkoutTemplate[] {
  if (template.test !== undefined) return [];
  const distance = (t: WorkoutTemplate) => Math.abs(durationMinutes(t, variant) - minutes);
  const fitting = ctx.lib
    .templates(template.category)
    .filter((t) => t.test === undefined && t.isLongRide === template.isLongRide && durationMinutes(t, variant) <= minutes + 5);
  const groups = new Map<string, WorkoutTemplate[]>();
  for (const t of fitting) groups.set(t.family, [...(groups.get(t.family) ?? []), t]);
  const best: WorkoutTemplate[] = [];
  for (const list of groups.values()) {
    let m = list[0]!;
    for (const t of list) if (distance(t) < distance(m)) m = t;
    best.push(m);
  }
  return sortedBy(best, (a, b) => (distance(a) !== distance(b) ? distance(a) < distance(b) : a.family < b.family));
}

/** The next workout after the current one among the close alternatives, wrapping round, so repeated shuffles cycle. */
export function nextAlternative(
  ctx: EngineContext,
  template: WorkoutTemplate,
  minutes: number,
  variant: RideVariant,
): WorkoutTemplate | undefined {
  const all = alternatives(ctx, template, minutes, variant);
  const closest = all[0];
  if (!closest) return undefined;
  const limit = Math.abs(durationMinutes(closest, variant) - minutes) + 15;
  const near = sortedBy(
    all.filter((t) => Math.abs(durationMinutes(t, variant) - minutes) <= limit),
    (a, b) => a.family < b.family,
  );
  if (!(near.length > 1 || near[0]?.family !== template.family)) return undefined;
  let index = near.findIndex((t) => t.family > template.family);
  if (index < 0) index = 0;
  return near[index]!.family === template.family ? near[(index + 1) % near.length] : near[index];
}
