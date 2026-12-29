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

/** A week's place in the cycle, without its sessions (they're in `sessions`): what the Plan screen heads each week with. */
export const PlanWeek = z.object({
  /** The week's Monday in the rider's time zone. */
  start: Day,
  phase: z.enum(["base", "build", "recovery"]),
  cycle: z.number().int(),
  weekInCycle: z.number().int(),
  targetTSS: z.number(),
  nudgeNotes: z.array(z.string()).optional(),
});
export type PlanWeek = z.infer<typeof PlanWeek>;

export const Plan = z.object({
  revision: z.number().int().nonnegative(),
  engineVersion: z.string().nullable(),
  /** The weeks overlapping the range asked, oldest first. */
  weeks: z.array(PlanWeek),
  sessions: z.array(PlannedSession),
});
export type Plan = z.infer<typeof Plan>;

/** One rider intent; the backend applies it to its latest revision under the rider's lock. */
export const PlanOp = z.discriminatedUnion("kind", [
  z.object({ kind: z.literal("move"), sessionId: z.string(), to: Day }),
  z.object({ kind: z.literal("swap"), sessionId: z.string(), option: z.string() }),
  z.object({ kind: z.literal("undoSwap"), sessionId: z.string() }),
  z.object({ kind: z.literal("anotherLikeThis"), sessionId: z.string() }),
  z.object({ kind: z.literal("ease") }),
  z.object({ kind: z.literal("makeLonger"), sessionId: z.string() }),
  z.object({ kind: z.literal("moveForReadiness"), sessionId: z.string() }),
  z.object({ kind: z.literal("skip"), sessionId: z.string() }),
  z.object({ kind: z.literal("break"), reason: z.enum(["sick", "injured", "travelling"]) }),
  z.object({ kind: z.literal("endBreak") }),
  /** The engine's TrainingBias (nudges per focus); null clears it. */
  z.object({ kind: z.literal("shape"), bias: z.object({ nudges: z.record(z.string(), z.unknown()) }).nullable() }),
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

/** The morning check-in: feeling 1 (awful) to 5 (great), soreness 1 (not sore) to 4 (very sore). */
export const CheckinAnswers = z.object({
  feeling: z.number().int().min(1).max(5).optional(),
  soreness: z.number().int().min(1).max(4).optional(),
});
export const Checkin = z.object({ date: Day, answers: CheckinAnswers });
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

/** Onboarding: the engine's AthleteProfile fields the rider set (defaults fill the rest), where they train and their time zone. */
export const Onboarding = z.object({
  profile: z
    .object({
      name: z.string().max(100),
      focus: z.enum(["gettingStarted", "comeback", "allRound", "climbing", "sprint", "endurance"]),
      weeklyHours: z.number().min(1).max(30),
      availability: z.record(z.enum(["1", "2", "3", "4", "5", "6", "7"]), z.number().int().min(0).max(600)),
      equipment: z.enum(["gym", "home", "none"]),
      hasSmartTrainer: z.boolean(),
      weightKg: z.number().min(30).max(200),
      sex: z.enum(["female", "male"]),
      ftpOverride: z.number().min(50).max(600),
      maxHeartRate: z.number().min(100).max(230),
      restingHeartRate: z.number().min(25).max(110),
      strengthPerWeek: z.number().int().min(0).max(4),
    })
    .partial()
    .catchall(z.unknown()),
  timeZone: z.string().min(1).max(64),
  trainingArea: z.object({ latitude: z.number().min(-90).max(90), longitude: z.number().min(-180).max(180) }).optional(),
});
export type Onboarding = z.infer<typeof Onboarding>;

/** A strength session as logged (the engine's StrengthLog), and the planned session it was, if any. */
export const StrengthUpload = z.object({
  log: z.object({
    templateID: z.string(),
    performedAt: z.iso.datetime(),
    durationMinutes: z.number().int().nonnegative(),
    exercises: z.array(z.object({
      exerciseID: z.string(),
      sets: z.array(z.object({ id: z.string(), reps: z.number(), weightKg: z.number(), rpe: z.number().optional(), completed: z.boolean() })),
    })),
    notes: z.string().max(5_000),
    sessionRPE: z.number().min(1).max(10).optional(),
  }),
  sessionId: z.string().optional(),
});
export type StrengthUpload = z.infer<typeof StrengthUpload>;

/** A workout from the builder, in workout notation. */
export const CustomWorkoutBody = z.object({
  name: z.string().min(1).max(200),
  notation: z.string().min(1).max(20_000),
  notes: z.string().max(5_000).default(""),
});
export const CustomWorkout = CustomWorkoutBody.extend({ id: z.string(), updatedAt: z.string() });
export type CustomWorkout = z.infer<typeof CustomWorkout>;
export const CustomWorkouts = z.object({ workouts: z.array(CustomWorkout) });

export const WorkoutPreviewRequest = z.object({
  name: z.string().max(200).default("Draft"),
  notation: z.string().min(1).max(20_000),
  variant: z.enum(["indoor", "outdoor"]).default("indoor"),
});

/** A provider as `/api/config` lists it; `configured` is false until its OAuth app is registered and its id set. */
export const ProviderInfo = z.object({
  id: z.string(),
  name: z.string(),
  capabilities: z.array(z.string()),
  configured: z.boolean(),
});
export type ProviderInfo = z.infer<typeof ProviderInfo>;
export const Config = z.object({ clerkPublishableKey: z.string(), providers: z.array(ProviderInfo) });
export type Config = z.infer<typeof Config>;

/** The rider's link to a provider, from `GET /api/providers`. */
export const ProviderLink = z.object({
  id: z.string(),
  connected: z.boolean(),
  athleteName: z.string().nullable(),
  connectedAt: z.number().nullable(),
});
export type ProviderLink = z.infer<typeof ProviderLink>;

export const ProgressRange = z.enum(["4w", "12w", "1y", "all"]);
export type ProgressRange = z.infer<typeof ProgressRange>;
export type * from "./views";
