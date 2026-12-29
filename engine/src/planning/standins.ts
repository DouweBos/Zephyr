// Stand-ins for metrics' readiness names (engine/src/metrics/readiness.ts) until they're on main; not exported from
// index.ts, so they can't clash. Reconcile: import theirs and delete this file.

export type ReadinessLevel = "ready" | "steady" | "recover";

/** Feeling's raw value, 1 awful to 5 great. */
export type Feeling = 1 | 2 | 3 | 4 | 5;
export const FEELING = { awful: 1, tired: 2, okay: 3, good: 4, great: 5 } as const;

/** Soreness's raw value, 1 not sore to 4 very sore. */
export type Soreness = 1 | 2 | 3 | 4;
