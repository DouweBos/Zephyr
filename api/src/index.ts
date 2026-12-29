// Request and response shapes shared by backend/ and web/; the Swift client mirrors them (spec/composites/backend.md).
import { z } from "zod";

/** Every API path sits under this prefix on zephyr.houwert.dev; the landing page and /app own the rest. */
export const API_PREFIX = "/api";

export const ErrorCode = z.enum([
  "bad_request",
  "unauthorized",
  "not_found",
  "conflict",
  "too_large",
  "rate_limited",
  "internal",
  "not_implemented",
  "provider_error",
  "unavailable",
]);
export type ErrorCode = z.infer<typeof ErrorCode>;
export const ErrorBody = z.object({ error: ErrorCode });

export const Me = z.object({ userId: z.string(), createdAt: z.number() });
export type Me = z.infer<typeof Me>;

/** A calendar day in the rider's time zone. */
export const Day = z.string().regex(/^\d{4}-\d{2}-\d{2}$/);

/** Field-level last write wins: each field carries the time the client set it. */
export const ProfileField = z.object({ value: z.unknown(), updatedAt: z.number() });
export const Profile = z.object({ fields: z.record(z.string(), ProfileField) });
export type Profile = z.infer<typeof Profile>;

export const PlannedSession = z.object({
  id: z.string(),
  date: Day,
  /** The engine's session, with its steps already expanded and its zones. */
  session: z.unknown(),
});
export type PlannedSession = z.infer<typeof PlannedSession>;

export const Plan = z.object({
  revision: z.number().int().nonnegative(),
  engineVersion: z.string().nullable(),
  sessions: z.array(PlannedSession),
});
export type Plan = z.infer<typeof Plan>;

/** One rider intent; the backend applies it to its latest revision under the rider's lock. */
export const PlanOp = z.discriminatedUnion("kind", [
  z.object({ kind: z.literal("move"), sessionId: z.string(), to: Day }),
  z.object({ kind: z.literal("swap"), sessionId: z.string(), option: z.string() }),
  z.object({ kind: z.literal("undoSwap"), sessionId: z.string() }),
  z.object({ kind: z.literal("anotherLikeThis"), sessionId: z.string() }),
  z.object({ kind: z.literal("ease"), days: z.number().int().positive() }),
  z.object({ kind: z.literal("makeLonger"), sessionId: z.string() }),
  z.object({ kind: z.literal("moveForReadiness"), sessionId: z.string() }),
  z.object({ kind: z.literal("skip"), sessionId: z.string() }),
  z.object({ kind: z.literal("break"), from: Day, to: Day }),
  z.object({ kind: z.literal("shape"), shape: z.record(z.string(), z.unknown()) }),
  z.object({ kind: z.literal("replanFromRides") }),
  z.object({ kind: z.literal("swapForCustom"), sessionId: z.string(), workoutId: z.string() }),
]);
export type PlanOp = z.infer<typeof PlanOp>;

export const PlanOpRequest = z.object({
  /** The client's id for the op, so a retry applies once. */
  opId: z.string().min(1).max(100),
  baseRevision: z.number().int().nonnegative(),
  op: PlanOp,
});
export type PlanOpRequest = z.infer<typeof PlanOpRequest>;

export const PlanOpResult = z.union([
  z.object({ applied: z.literal(true), plan: Plan, changed: z.array(z.string()) }),
  z.object({ applied: z.literal(false), reason: z.string() }),
]);
export type PlanOpResult = z.infer<typeof PlanOpResult>;

export const Checkin = z.object({
  date: Day,
  /** The morning check-in's answers. */
  answers: z.record(z.string(), z.unknown()),
});
export type Checkin = z.infer<typeof Checkin>;

/** One iPhone day reduced to its summary; raw Health samples never leave the phone. */
export const HealthDay = z.object({
  date: Day,
  hrvMs: z.number().nullable(),
  restingHr: z.number().nullable(),
  sleepS: z.number().nullable(),
}).strict();
export type HealthDay = z.infer<typeof HealthDay>;
export const HealthDays = z.object({ days: z.array(HealthDay).max(400) }).strict();

export const ChangeKind = z.enum(["profile", "plan", "checkin", "health", "activity", "workout", "progress"]);
export const Change = z.object({ seq: z.number().int(), kind: ChangeKind, id: z.string(), at: z.number() });
export type Change = z.infer<typeof Change>;
export const Changes = z.object({ changes: z.array(Change), cursor: z.number().int() });
export type Changes = z.infer<typeof Changes>;

export const Activity = z.object({
  id: z.string(),
  startedAt: z.string().nullable(),
  source: z.string().nullable(),
  /** Recomputed by the backend from the FIT; the device's own figures are discarded. */
  summary: z.unknown(),
});
export type Activity = z.infer<typeof Activity>;
export const Activities = z.object({ activities: z.array(Activity) });
