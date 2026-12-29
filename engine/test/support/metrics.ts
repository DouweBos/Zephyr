// Shared inputs for the metrics goldens: the fixture rider's histories and Health readings, and run-length streams.
import type { Activity } from "../../src/index";
import { loadGolden } from "./golden";

const fixtures = loadGolden("metrics/fixtures");

/** A fixture history or Health readings by name (`activities-spring`, `health-autumn`). */
export function fixture<T = Activity[]>(name: string): T {
  const c = fixtures.cases.find((x) => x.name === name);
  if (!c) throw new Error(`No fixture ${name}`);
  return c.output as T;
}

/** A stream from run-length segments `[watts, seconds, wobble]`, as MetricsGolden.expand writes them. */
export function expand(segments: number[][]): number[] {
  const out: number[] = [];
  for (const [w, n, wobble] of segments) for (let i = 0; i < n!; i++) out.push(w! + wobble! * ((i % 7) - 3));
  return out;
}
