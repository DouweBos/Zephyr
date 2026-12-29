import { CalendarArrowUp, Shuffle, SkipForward } from "lucide-react";
import { addDays, mondayOf, today, weekday } from "../lib/dates";
import type { PlanOp } from "@zephyr/api";
import type { MenuGroup } from "./Menu";

/** Days a session can move to with Move to: the days left this week after today, never its own day. */
export function moveTargets(sessionDay: string, now: string = today()): string[] {
  const sunday = addDays(mondayOf(now), 6);
  if (sessionDay > sunday || sessionDay < mondayOf(now)) return [];
  const out: string[] = [];
  for (let d = now; d <= sunday; d = addDays(d, 1)) if (d !== sessionDay) out.push(d);
  return out;
}

/** A session's menu: Move to (so dragging is never the only way), Another like this, Skip. */
export function sessionMenu(opts: {
  id: string;
  day: string;
  planned: boolean;
  shuffle: boolean;
  run: (op: PlanOp) => void;
}): MenuGroup[] {
  if (!opts.planned) return [];
  const groups: MenuGroup[] = [];
  const targets = moveTargets(opts.day);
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
  if (opts.shuffle) more.push({ label: "Another workout like this", icon: <Shuffle size={16} aria-hidden="true" />, onSelect: () => opts.run({ kind: "anotherLikeThis", sessionId: opts.id }) });
  more.push({ label: "Skip", icon: <SkipForward size={16} aria-hidden="true" />, onSelect: () => opts.run({ kind: "skip", sessionId: opts.id }) });
  groups.push({ entries: more });
  return groups;
}
