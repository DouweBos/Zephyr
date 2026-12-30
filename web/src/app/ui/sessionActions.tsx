import { CalendarArrowUp, Shuffle, SkipForward } from "lucide-react";
import { today, weekday } from "../lib/dates";
import type { PlanOp, SessionActions } from "@zephyr/api";
import type { MenuGroup } from "./Menu";

/** The days the planner would move a session to, as the plan's actions say: none for a session without any. */
export function moveTargets(actions: SessionActions | undefined): string[] {
  return (actions?.moveTo ?? []).filter((d) => d.allowed).map((d) => d.day);
}

/** A session's menu: Move to (so dragging is never the only way), Another like this when the planner allows it, Skip. */
export function sessionMenu(opts: {
  id: string;
  planned: boolean;
  actions: SessionActions | undefined;
  run: (op: PlanOp) => void;
}): MenuGroup[] {
  if (!opts.planned) return [];
  const groups: MenuGroup[] = [];
  const targets = moveTargets(opts.actions);
  if (targets.length > 0) {
    groups.push({
      heading: "Move to",
      entries: targets.map((d) => ({
        label: d === today() ? "Today" : weekday(d),
        icon: <CalendarArrowUp size={16} aria-hidden="true" />,
        onSelect: () => opts.run({ kind: "move", sessionId: opts.id, to: d }),
      })),
    });
  }
  const more = [];
  if (opts.actions?.anotherLikeThis.allowed) more.push({ label: "Another workout like this", icon: <Shuffle size={16} aria-hidden="true" />, onSelect: () => opts.run({ kind: "anotherLikeThis", sessionId: opts.id }) });
  more.push({ label: "Skip", icon: <SkipForward size={16} aria-hidden="true" />, onSelect: () => opts.run({ kind: "skip", sessionId: opts.id }) });
  groups.push({ entries: more });
  return groups;
}
