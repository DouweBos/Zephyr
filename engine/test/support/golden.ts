import bridgedJson from "../golden/world/world-bridged.json";
import type { World } from "../../src/events/world";
// Loads the Swift engine's goldens (written by scripts/write-goldens.sh) and compares the TypeScript engine's answers
// with them (spec/composites/backend.md, Parity).
import { readFileSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { afterAll, expect } from "vitest";
import { TrainingCalendar } from "../../src/core/calendar";
import { counterIds, type EngineContext } from "../../src/core/context";
import { bundledLibrary } from "../../src/index";
import type { Library } from "../../src/library/library";

export interface GoldenCase<I = any, O = any> {
  name: string;
  input: I;
  output: O;
}

export interface GoldenFile<I = any, O = any> {
  timeZone: string;
  catalog: string;
  cases: GoldenCase<I, O>[];
}

export const NOW_SENTINEL = "2001-01-01T00:00:00Z";

/**
 * `ZEPHYR_REWRITE_GOLDENS=1 npx vitest run` writes the TypeScript answer over each case that differs, for a deliberate
 * change to frozen behaviour (their Swift is gone); review the diff before committing it.
 */
const REWRITE = process.env.ZEPHYR_REWRITE_GOLDENS === "1";
const owners = new WeakMap<GoldenCase, { path: string; file: GoldenFile; original: GoldenCase }>();
// A test may compare against a copy of the case (`{ ...c, output }`); its input is still the original's.
const byInput = new WeakMap<object, { path: string; file: GoldenFile; original: GoldenCase }>();
const dirty = new Map<string, GoldenFile>();
if (REWRITE) {
  afterAll(() => {
    for (const [path, file] of dirty) writeFileSync(path, JSON.stringify(file));
    dirty.clear();
  });
}

export function loadGolden<I = any, O = any>(name: string): GoldenFile<I, O> {
  const path = fileURLToPath(new URL(`../golden/${name}.json`, import.meta.url));
  const file = JSON.parse(readFileSync(path, "utf8")) as GoldenFile<I, O>;
  if (REWRITE) {
    for (const c of file.cases) {
      owners.set(c, { path, file, original: c });
      if (c.input && typeof c.input === "object") byInput.set(c.input, { path, file, original: c });
    }
  }
  return file;
}

/** A context in the goldens' time zone, with ids the comparison relabels. */
export function goldenContext(file: GoldenFile, lib: Library = bundledLibrary()): EngineContext {
  return { lib, cal: new TrainingCalendar(file.timeZone), now: NOW_SENTINEL, newId: counterIds() };
}

/**
 * Relative tolerance for floating point. Swift's `pow`, `exp` and `log` come from Darwin's libm and JavaScript's from
 * V8; they can differ in the last bit, and sums carry it on. Integers, strings and booleans compare exactly.
 */
export const FLOAT_TOLERANCE = 1e-9;

const FRESH_ID = /^(.*?)(id-\d+|gen-\d+)$/;

function strings(value: unknown, into: Set<string>): Set<string> {
  if (typeof value === "string") into.add(value);
  else if (Array.isArray(value)) for (const v of value) strings(v, into);
  else if (value && typeof value === "object") for (const v of Object.values(value)) strings(v, into);
  return into;
}

/**
 * Ids made during the call (Swift's UUIDs, written `id-N`; the engine's `gen-N`) become `#1`, `#2`, … in order of
 * appearance, keys sorted; `at` and `updatedAt` stamps become the sentinel. Ids that came in with the input stay.
 */
export function normalize(value: unknown, input: unknown): unknown {
  const known = strings(input, new Set());
  const labels = new Map<string, string>();
  const walk = (v: unknown, key?: string): unknown => {
    if (typeof v === "string") {
      if ((key === "at" || key === "updatedAt") && /^\d{4}-/.test(v)) return NOW_SENTINEL;
      const m = FRESH_ID.exec(v);
      if (m && !known.has(v)) {
        const label = labels.get(m[2]!) ?? `#${labels.size + 1}`;
        labels.set(m[2]!, label);
        return `${m[1]}${label}`;
      }
      return v;
    }
    if (Array.isArray(v)) return v.map((x) => walk(x));
    if (v && typeof v === "object") {
      const out: Record<string, unknown> = {};
      for (const k of Object.keys(v).sort()) {
        const x = (v as Record<string, unknown>)[k];
        if (x !== undefined) out[k] = walk(x, k);
      }
      return out;
    }
    return v;
  };
  return walk(value);
}

/** Every difference between two JSON values, by path, numbers within `FLOAT_TOLERANCE`. */
export function differences(actual: unknown, expected: unknown, path = "$", out: string[] = []): string[] {
  if (out.length > 20) return out;
  if (typeof expected === "number" && typeof actual === "number") {
    const scale = Math.max(1, Math.abs(expected), Math.abs(actual));
    if (!(Math.abs(actual - expected) <= FLOAT_TOLERANCE * scale) && !(Number.isNaN(actual) && Number.isNaN(expected))) {
      out.push(`${path}: ${actual} != ${expected}`);
    }
    return out;
  }
  if (Array.isArray(expected) || Array.isArray(actual)) {
    if (!Array.isArray(expected) || !Array.isArray(actual)) {
      out.push(`${path}: ${JSON.stringify(actual)?.slice(0, 200)} != ${JSON.stringify(expected)?.slice(0, 200)}`);
      return out;
    }
    if (actual.length !== expected.length) out.push(`${path}: length ${actual.length} != ${expected.length}`);
    for (let i = 0; i < Math.min(actual.length, expected.length); i++) differences(actual[i], expected[i], `${path}[${i}]`, out);
    return out;
  }
  if (expected && typeof expected === "object" && actual && typeof actual === "object") {
    const keys = new Set([...Object.keys(expected), ...Object.keys(actual)]);
    for (const k of [...keys].sort()) {
      // Swift writes a nil in a dictionary as null and leaves it out of a struct; both mean "absent".
      const a = (actual as Record<string, unknown>)[k] ?? undefined;
      const e = (expected as Record<string, unknown>)[k] ?? undefined;
      if (a === undefined && e === undefined) continue;
      if (a === undefined || e === undefined) {
        out.push(`${path}.${k}: ${JSON.stringify(a)?.slice(0, 200)} != ${JSON.stringify(e)?.slice(0, 200)}`);
        continue;
      }
      differences(a, e, `${path}.${k}`, out);
    }
    return out;
  }
  if (actual !== expected) out.push(`${path}: ${JSON.stringify(actual)} != ${JSON.stringify(expected)}`);
  return out;
}

/** Asserts the engine's answer matches Swift's for one case. */
export function expectParity(actual: unknown, golden: GoldenCase): void {
  const a = normalize(JSON.parse(JSON.stringify(actual ?? null)), golden.input);
  const e = normalize(golden.output, golden.input);
  const diffs = differences(a, e);
  const owner =
    REWRITE && diffs.length > 0
      ? (owners.get(golden) ?? (golden.input && typeof golden.input === "object" ? byInput.get(golden.input) : undefined))
      : undefined;
  if (owner) {
    owner.original.output = normalize(JSON.parse(JSON.stringify(actual ?? null)), golden.input);
    dirty.set(owner.path, owner.file);
    return;
  }
  expect(diffs, `case ${golden.name}`).toEqual([]);
}

/** Aeolia's routes as they were when Swift froze these goldens, its classic climbs still bridged off the coast: since then
 * they moved deliberately behind Summit Isle's gates and start at their foot, which Swift never saw. */
export const bridged = bridgedJson as unknown as World;
