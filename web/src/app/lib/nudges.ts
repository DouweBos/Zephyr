import { biasSummary } from "@zephyr/engine/src/planning/bias";
import type { TrainingBias } from "./engine";
import { dayOfInstant, shortDate } from "./dates";

/** The engine's one-line summary of the nudges, with their end: "More threshold and sweet spot, harder VO2max, until 18 Jan". */
export function nudgeSentence(bias: TrainingBias | null | undefined): string | null {
  if (!bias) return null;
  const line = biasSummary(bias);
  if (!line) return null;
  const ends = Object.values(bias.nudges).flatMap((n) => (n?.until ? [n.until] : []));
  const until = ends.sort()[0];
  return until ? `${line}, until ${shortDate(dayOfInstant(until))}` : line;
}
