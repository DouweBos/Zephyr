// The training engine: pure functions, ported from ZephyrKit spec by spec (spec/engine/). No clock, no I/O.
import catalogJson from "../catalog/catalog.json";

/** Recorded on every plan revision, so a bug report can name the engine that made it. */
export const ENGINE_VERSION = "0.0.0";

export interface Catalog {
  version: string;
  workouts: unknown[];
  exercises: unknown[];
  strengthSessions: unknown[];
}

export const catalog: Catalog = catalogJson as Catalog;
