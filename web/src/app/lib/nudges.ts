import { focusPhrase, NUDGE_FOCUSES, type TrainingBias } from "./engine";
import { shortDate, dayOfInstant } from "./dates";

/** The nudges in words, as the apps' line reads: "More threshold and sweet spot, harder VO2max, until 18 Jan". */
export function nudgeSentence(bias: TrainingBias | null | undefined): string | null {
  if (!bias) return null;
  const parts: string[] = [];
  let until: string | undefined;
  for (const focus of NUDGE_FOCUSES) {
    const n = bias.nudges[focus];
    if (!n) continue;
    const phrase = focusPhrase(focus);
    if (n.amount <= -2 && focus === "strength") parts.push("no strength");
    else if (n.amount !== 0) parts.push(`${n.amount > 1 ? "much more" : n.amount > 0 ? "more" : n.amount < -1 ? "much less" : "less"} ${phrase}`);
    if (n.intensity !== 0) parts.push(`${n.intensity > 1 ? "much harder" : n.intensity > 0 ? "harder" : n.intensity < -1 ? "much easier" : "easier"} ${phrase}`);
    if (n.until && (!until || n.until < until)) until = n.until;
  }
  if (parts.length === 0) return null;
  const text = parts.join(", ") + (until ? `, until ${shortDate(dayOfInstant(until))}` : "");
  return text[0]!.toUpperCase() + text.slice(1);
}
