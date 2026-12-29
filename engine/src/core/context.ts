// What every engine call needs besides its inputs: the library, the rider's calendar, the time and fresh ids. The
// engine reads no clock and no global random source (spec/composites/backend.md, Consistency).
import type { Library } from "../library/library";
import type { Instant, TrainingCalendar } from "./calendar";

export interface EngineContext {
  lib: Library;
  cal: TrainingCalendar;
  /** Stands in for Swift's `.now` where the engine stamps a record (a plan's `updatedAt`, a swap's `at`). */
  now: Instant;
  /** Fresh ids for new sessions and swap groups, where ZephyrKit used `UUID()`. */
  newId: () => string;
}

/** Ids `gen-1`, `gen-2`, …: deterministic, for tests and for replaying an op. */
export function counterIds(prefix = "gen-"): () => string {
  let n = 0;
  return () => `${prefix}${++n}`;
}
