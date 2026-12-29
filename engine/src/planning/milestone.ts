// The next landmark in the block (BlockMilestone.swift): the coming recovery week or the next fitness test.
import type { Instant } from "../core/calendar";
import type { EngineContext } from "../core/context";
import type { TrainingPlan } from "../core/models";
import { isRideKind, sortByDate, templateIdOf } from "./plan";

export interface BlockMilestone {
  kind: "recoveryWeek" | "test";
  /** The recovery week's Monday or the test's day. */
  date: Instant;
  name: string;
  sessionID?: string;
}

/** Whichever comes first; the recovery week the rider is in doesn't count. */
export function nextMilestone(ctx: EngineContext, plan: TrainingPlan, today: Instant): BlockMilestone | undefined {
  const day = ctx.cal.startOfDay(today);
  const thisWeek = ctx.cal.startOfWeek(today);
  const recoveryWeek = plan.weeks.find((w) => w.phase === "recovery" && w.start > thisWeek);
  const recovery: BlockMilestone | undefined = recoveryWeek
    ? { kind: "recoveryWeek", date: recoveryWeek.start, name: "Recovery week" }
    : undefined;
  const upcoming = plan.weeks.flatMap((w) => w.sessions).filter((s) => s.status === "planned" && s.date >= day && isRideKind(s.kind));
  sortByDate(upcoming, (s) => s.date);
  let test: BlockMilestone | undefined;
  for (const s of upcoming) {
    const template = ctx.lib.template(templateIdOf(s.kind));
    if (template && template.test !== undefined) {
      test = { kind: "test", date: s.date, name: template.name, sessionID: s.id };
      break;
    }
  }
  if (recovery && test) return test.date <= recovery.date ? test : recovery;
  return test ?? recovery;
}
