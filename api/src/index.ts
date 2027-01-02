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
export const Profile = z.object({
  fields: z.record(z.string(), ProfileField),
  /** The engine's whole AthleteProfile, defaults, check-ins and health included, as the apps cache it. */
  profile: z.unknown(),
  onboarded: z.boolean(),
});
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

/** Whether the planner would take an action, and its reason when it wouldn't. */
export const Allowed = z.object({ allowed: z.boolean(), reason: z.string().optional() });
export type Allowed = z.infer<typeof Allowed>;

/**
 * What the planner allows on one planned session from today on, so clients show only what it would take: each day it
 * could move to (the rest of its week, today on, other than its own), riding it indoors, another workout like it, and
 * the strength session of about its load it swaps for (the `swap` op's option id), when there is one.
 */
export const SessionActions = z.object({
  moveTo: z.array(Allowed.extend({ day: Day })),
  rideIndoors: Allowed,
  anotherLikeThis: Allowed,
  strength: z.object({ option: z.string(), templateID: z.string(), tss: z.number() }).nullable(),
});
export type SessionActions = z.infer<typeof SessionActions>;

export const Plan = z.object({
  revision: z.number().int().nonnegative(),
  engineVersion: z.string().nullable(),
  /** The weeks overlapping the range asked, oldest first. */
  weeks: z.array(PlanWeek),
  /** The engine's whole TrainingPlan (weeks, phases, targets, nudge notes), as the apps cache and ride it. */
  plan: z.unknown(),
  sessions: z.array(PlannedSession),
  /** By session id: what the planner allows on each planned session from today on, as of today. */
  actions: z.record(z.string(), SessionActions),
});
export type Plan = z.infer<typeof Plan>;

/** One rider intent; the backend applies it to its latest revision under the rider's lock. */
export const PlanOp = z.discriminatedUnion("kind", [
  z.object({ kind: z.literal("move"), sessionId: z.string(), to: Day }),
  /** A swap option by its id (`indoor`, `strength-<id>`, `move-<day>`), as Today's weather card and a session's actions offer them. */
  z.object({ kind: z.literal("swap"), sessionId: z.string(), option: z.string(), reason: z.string().max(200).optional() }),
  z.object({ kind: z.literal("undoSwap"), sessionId: z.string() }),
  z.object({ kind: z.literal("anotherLikeThis"), sessionId: z.string() }),
  z.object({ kind: z.literal("ease") }),
  z.object({ kind: z.literal("makeLonger"), sessionId: z.string() }),
  z.object({ kind: z.literal("moveForReadiness"), sessionId: z.string() }),
  z.object({ kind: z.literal("skip"), sessionId: z.string() }),
  z.object({ kind: z.literal("break"), reason: z.enum(["sick", "injured", "travelling"]) }),
  z.object({ kind: z.literal("endBreak") }),
  /**
   * The engine's TrainingBias (nudges per focus); null clears it. `forThisBlock` ends every nudge with the current block,
   * false keeps them until changed, and left out they keep the ends they carry.
   */
  z.object({
    kind: z.literal("shape"),
    bias: z.object({ nudges: z.record(z.string(), z.unknown()) }).nullable(),
    forThisBlock: z.boolean().optional(),
  }),
  z.object({ kind: z.literal("replanFromRides") }),
  /** A workout from the library or the rider's own in for a planned session. */
  z.object({ kind: z.literal("swapWorkout"), sessionId: z.string(), workoutId: z.string() }),
  z.object({ kind: z.literal("schedule"), workoutId: z.string(), day: Day }),
  z.object({ kind: z.literal("setVariant"), sessionId: z.string(), variant: z.enum(["indoor", "outdoor"]) }),
  /**
   * Undo: puts back the sessions the change that made `revision` touched, as they were before it. Refused when a later
   * change touched them since.
   */
  z.object({ kind: z.literal("undo"), revision: z.number().int().positive() }),
  /** A settings change: the engine's AthleteProfile fields it sets (null clears one); the rest of this week replans. */
  z.object({ kind: z.literal("settings"), fields: z.record(z.string().min(1).max(64), z.unknown()) }),
  /** "Train my limiter" on (for the rest of this block, at the rider profile's limiter) or off. */
  z.object({ kind: z.literal("limiter"), on: z.boolean() }),
]);
export type PlanOp = z.infer<typeof PlanOp>;

export const PlanOpRequest = z.object({
  /** The client's id for the op, so a retry applies once. */
  opId: z.string().min(1).max(100),
  baseRevision: z.number().int().nonnegative(),
  op: PlanOp,
});
export type PlanOpRequest = z.infer<typeof PlanOpRequest>;

/** A day "Shape my training" rewrote (the engine's PlanDayChange); `sessionID` is its first session after. */
export const PlanDayChange = z.object({
  date: z.string(),
  before: z.array(z.string()),
  after: z.array(z.string()),
  sessionID: z.string().optional(),
});

export const PlanOpResult = z.union([
  z.object({
    applied: z.literal(true),
    plan: Plan,
    changed: z.array(z.string()),
    /** What the replan said it changed (the engine's ReplanChange messages), shown once on Today. */
    messages: z.array(z.string()),
    /** The planner's warnings about the result (a swap's, a schedule's). */
    warnings: z.array(z.string()),
    /** The session the op made or changed, and the workout it now rides, when there is one. */
    sessionId: z.string().optional(),
    workoutId: z.string().optional(),
    /** "Shape my training": each day of the next two weeks it rewrote, its sessions' names before and after. */
    days: z.array(PlanDayChange).optional(),
    /** "Shape my training": each reason a plan rule (weekly load, rest days, recovery weeks) held a nudge back. */
    heldBack: z.array(z.string()).optional(),
    /** The sentence the apps show for the op, when the planner has one (coming back from a break says how). */
    notice: z.string().optional(),
  }),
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

export const ChangeKind = z.enum(["profile", "plan", "checkin", "health", "activity", "workout", "progress", "delivery"]);
export const Change = z.object({ seq: z.number().int(), kind: ChangeKind, id: z.string(), at: z.number() });
export type Change = z.infer<typeof Change>;
export const Changes = z.object({ changes: z.array(Change), cursor: z.number().int() });
export type Changes = z.infer<typeof Changes>;

/** The engine's Activity; lists leave out its per-second streams. */
export const Activities = z.object({ activities: z.array(z.record(z.string(), z.unknown())) });

/**
 * A ride recorded on a device (the engine's Activity, streams included): raw data and claims (the session, workout and
 * route it rode, its route start). The backend scores and judges it from its streams and the plan, so the device's
 * own figures and verdicts (load, compliance, `sessionTSS`, segment efforts) are discarded, an event result is kept
 * only as provisional, and the week replans.
 */
export const ActivityUpload = z.object({
  activity: z.object({ id: z.string(), startDate: z.string(), durationSec: z.number() }).catchall(z.unknown()),
});
export type ActivityUpload = z.infer<typeof ActivityUpload>;

/** The rider's effort rating for an activity, 1 to 10. */
export const ActivityRating = z.object({ sessionRPE: z.number().int().min(1).max(10) });

/** One power-holding interval of a workout as the server judged it. */
export const ComplianceInterval = z.object({
  index: z.number().int(),
  seconds: z.number(),
  averageWatts: z.number(),
  targetWatts: z.number(),
  allOut: z.boolean(),
});

/** How closely a ride followed its workout (the engine's WorkoutCompliance). */
export const ComplianceAnswer = z.object({
  intervals: z.array(ComplianceInterval),
  loadRatio: z.number().optional(),
  plannedTSS: z.number().optional(),
  actualTSS: z.number().optional(),
  timeInZone: z.record(z.string(), z.number()),
});

/** The server's verdict on a ridden session. */
export const SessionReviewAnswer = z.object({
  sessionId: z.string(),
  verdict: z.enum(["asPlanned", "overdone", "cutShort"]),
  compliance: ComplianceAnswer.nullable(),
});

export const EarnedItem = z.object({ title: z.string(), symbol: z.string() });
export const LevelAnswer = z.object({ number: z.number().int(), xp: z.number(), startXP: z.number(), nextXP: z.number().optional() });

/** What a ride earned, as the server works it out: its XP and bonus, the level after it and what it reached. */
export const ProgressMoment = z.object({
  xp: z.number(),
  bonus: z.enum(["none", "onPlan", "nailed"]),
  bonusXP: z.number(),
  level: LevelAnswer,
  previousLevel: z.number().int(),
  unlocks: z.array(EarnedItem),
  routeBadges: z.array(EarnedItem),
  achievements: z.array(EarnedItem),
  /** Drops the ride earned and frame stages it reached (spec/engine/equipment.md). */
  drops: z.number().int().optional(),
  stages: z.array(EarnedItem).optional(),
});
export type ProgressMoment = z.infer<typeof ProgressMoment>;

/** What a write that replans answers: the plan when it changed, and the activity it stored. */
export const ReplanAnswer = z.object({
  changed: z.array(z.string()),
  /** What the replan said it changed (the engine's ReplanChange messages), for the re-plan banner. */
  messages: z.array(z.string()),
  plan: Plan.optional(),
  activity: z.unknown().optional(),
  /** Rides an import or upload added to the history (not replaced or already there). */
  added: z.number().int().optional(),
  /** A device's ride (`PUT /api/activities/:id`, `PUT /api/fit/:id`): the server's verdict on its session, null without one. */
  review: SessionReviewAnswer.nullable().optional(),
  /** A device's ride: what it earned; it replaces the figures the device showed provisionally. */
  progress: ProgressMoment.optional(),
});
export type ReplanAnswer = z.infer<typeof ReplanAnswer>;

/**
 * What `PUT /api/fit/:id` answers: the file's key, the providers it went on to, and what reading it did: `scored` (the
 * ride's numbers recomputed from it and the week replanned, with the replan's answer), `waiting` (no ride under the id
 * yet: its upload will read the file), `unreadable` (stored, not a FIT it can read) or `noRide` (a FIT without records).
 */
export const FitUploadAnswer = ReplanAnswer.partial().extend({
  key: z.string(),
  uploads: z.record(z.string(), z.string()),
  fit: z.enum(["scored", "waiting", "unreadable", "noRide"]),
});
export type FitUploadAnswer = z.infer<typeof FitUploadAnswer>;

/** Pulls a connected provider's rides since `after` (epoch seconds) into the history, and replans. */
export const ProviderImport = z.object({ after: z.number().int().nonnegative() });

/** The profile fields onboarding and the settings op take, each bounded (strength: 0 off, 1 or 2 a week). */
export const OnboardingProfile = z.object({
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
    strengthPerWeek: z.number().int().min(0).max(2),
});

/** Onboarding: the engine's AthleteProfile fields the rider set (defaults fill the rest), where they train and their time zone. */
export const Onboarding = z.object({
  profile: OnboardingProfile.partial().catchall(z.unknown()),
  timeZone: z.string().min(1).max(64),
  /** Where the rider rides, asked in onboarding on every client; kept only to about 11 km. */
  trainingArea: z
    .object({ latitude: z.number().min(-90).max(90), longitude: z.number().min(-180).max(180), name: z.string().max(200).optional() })
    .optional(),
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
      /** Holds and carries: each set's reps are seconds. */
      isTimed: z.boolean().optional(),
      skipped: z.boolean().optional(),
      /** The session's exercise this one was swapped in for. */
      replaces: z.string().optional(),
      sets: z.array(z.object({ id: z.string(), reps: z.number(), weightKg: z.number(), rpe: z.number().optional(), completed: z.boolean() })),
    })),
    notes: z.string().max(5_000),
    sessionRPE: z.number().min(1).max(10).optional(),
    equipment: z.enum(["gym", "home", "none"]).optional(),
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

/** One of the builder's blocks, as `POST /api/workouts/preview` writes it into notation. */
const BlockStep = z.object({
  durationSec: z.number().int(),
  power: z.number(),
  cadence: z.number().int().optional(),
  allOut: z.boolean().default(false),
  cue: z.string().max(500).default(""),
});
export const WorkoutBlock = z.object({
  kind: z.enum(["warmup", "steady", "intervals", "set", "ramp", "freeRide", "cooldown"]),
  durationSec: z.number().int(),
  power: z.number(),
  powerEnd: z.number(),
  cadence: z.number().int().optional(),
  allOut: z.boolean().default(false),
  repeats: z.number().int(),
  offDurationSec: z.number().int(),
  offPower: z.number(),
  offCadence: z.number().int().optional(),
  cue: z.string().max(500).default(""),
  steps: z.array(BlockStep).max(8).default([]),
});

/** A draft in the builder, as notation or as the builder's blocks; the answer carries both, and the expanded workout. */
export const WorkoutPreviewRequest = z
  .object({
    name: z.string().max(200).default("Draft"),
    notation: z.string().min(1).max(20_000).optional(),
    blocks: z.array(WorkoutBlock).min(1).max(200).optional(),
    variant: z.enum(["indoor", "outdoor"]).default("indoor"),
  })
  .refine((r) => (r.notation === undefined) !== (r.blocks === undefined), "notation or blocks");

/** A library or custom workout in for a planned session, previewed (`POST /api/plan/preview`); warnings come as sentences. */
export const SwapPreviewRequest = z.object({ sessionId: z.string(), workoutId: z.string() });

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

/** `POST /api/providers/:id/authorize`'s optional body: "web" makes the callback return to `/app/connections` on this origin. */
export const OAuthAuthorize = z.object({ client: z.enum(["app", "web"]).optional() });

/** The rider's link to a provider, from `GET /api/providers`. */
export const ProviderLink = z.object({
  id: z.string(),
  connected: z.boolean(),
  athleteName: z.string().nullable(),
  connectedAt: z.number().nullable(),
});
export type ProviderLink = z.infer<typeof ProviderLink>;

/**
 * `POST /api/plan/send`: the backend builds the rides (the next seven days', or the sessions named) at the rider's FTP and
 * sends them to each connected workout destination, or only to `provider`. Zwift gets the indoor ones.
 */
export const PlanSend = z.object({
  provider: z.string().min(1).max(32).optional(),
  sessionIds: z.array(z.string().min(1).max(128)).min(1).max(50).optional(),
  /** A workout of the library or the rider's own, sent on its own for today, indoors, instead of the plan's rides. */
  workoutId: z.string().min(1).max(128).optional(),
});
export type PlanSend = z.infer<typeof PlanSend>;
export const WorkoutDelivery = z.object({
  id: z.string(),
  externalId: z.string().nullable(),
  status: z.enum(["sent", "unsupported", "failed"]),
  message: z.string().nullable(),
});
export const PlanSendAnswer = z.object({
  deliveries: z.array(z.object({ provider: z.string(), sent: z.number().int(), failed: z.boolean(), results: z.array(WorkoutDelivery) })),
});
export type PlanSendAnswer = z.infer<typeof PlanSendAnswer>;

/** `PUT /api/plan/calendar/:provider`: on puts today and the six days after on the provider's calendar, off takes Zephyr's entries off. */
export const PlanCalendar = z.object({ on: z.boolean() });
export const PlanCalendarAnswer = z.object({ sent: z.number().int(), removed: z.number().int() });
export type PlanCalendarAnswer = z.infer<typeof PlanCalendarAnswer>;

/** `GET /api/plan/calendar`: Plan in your calendar's events from today on, for the apps to write to their own calendar. */
export const PlanCalendarEvent = z.object({
  sessionId: z.string(),
  title: z.string(),
  day: Day,
  notes: z.string(),
  minutes: z.number().int(),
  /** A timed block's start at the rider's training time; null is all day. */
  start: z.iso.datetime().nullable(),
});
export type PlanCalendarEvent = z.infer<typeof PlanCalendarEvent>;
export const PlanCalendarEvents = z.object({ events: z.array(PlanCalendarEvent) });
export type PlanCalendarEvents = z.infer<typeof PlanCalendarEvents>;

/** A workout destination's state for the account: its calendar toggle and when it last received workouts. */
export const DeliveryDestination = z.object({
  provider: z.string(),
  calendar: z.boolean(),
  lastSentAt: z.number().nullable(),
  lastCalendarAt: z.number().nullable(),
});
/**
 * `GET /api/delivery`: the account's sending settings, the same on every client. `autoSend` sends each connected
 * destination the coming rides a replan changed; `pastRidesOffered` names providers already offered past rides.
 */
export const DeliveryState = z.object({
  autoSend: z.boolean(),
  pastRidesOffered: z.array(z.string()),
  destinations: z.array(DeliveryDestination),
});
export type DeliveryState = z.infer<typeof DeliveryState>;
/** `PATCH /api/delivery`. */
export const DeliveryPatch = z.object({
  autoSend: z.boolean().optional(),
  pastRidesOffered: z.array(z.string().min(1).max(32)).max(8).optional(),
});
export type DeliveryPatch = z.infer<typeof DeliveryPatch>;

/** A Zwift workout file the backend built, for the Mac's Zwift folder or for sharing; `sessionId` when it's a planned ride. */
export const ZwoFile = z.object({ name: z.string(), sessionId: z.string().nullable(), xml: z.string() });
export type ZwoFile = z.infer<typeof ZwoFile>;
/** `GET /api/plan/zwo`: the coming week's indoor rides (or `?sessionId=` one planned ride) as .zwo files. */
export const ZwoFiles = z.object({ files: z.array(ZwoFile) });
export type ZwoFiles = z.infer<typeof ZwoFiles>;

/** `POST /api/providers/:id/backfill`'s body and answer: the rider's stored Zephyr rides from the last `days` uploaded once. */
export const RideBackfill = z.object({ days: z.number().int().min(1).max(90) });
export const RideBackfillAnswer = z.object({
  rides: z.number().int(),
  sent: z.number().int(),
  already: z.number().int(),
  rejected: z.number().int(),
  failed: z.number().int(),
});
export type RideBackfillAnswer = z.infer<typeof RideBackfillAnswer>;

/** A place from `GET /api/places?q=`, its position rounded to about 10 km: a training area, never an address. */
export const Place = z.object({
  name: z.string(),
  region: z.string().nullable(),
  country: z.string().nullable(),
  latitude: z.number(),
  longitude: z.number(),
});
export type Place = z.infer<typeof Place>;
export const Places = z.object({ places: z.array(Place) });

/** The profile's `trainingArea` field: where weather swaps read the forecast, with the place's name when one was searched. */
export const TrainingArea = z.object({
  latitude: z.number().min(-90).max(90),
  longitude: z.number().min(-180).max(180),
  name: z.string().max(200).optional(),
});
export type TrainingArea = z.infer<typeof TrainingArea>;

/** `POST /api/activities/import?fileName=`: a ride file (.fit, .gpx or .tcx) read here into the history, and the replan. */
export const RideImportAnswer = ReplanAnswer.extend({
  format: z.enum(["fit", "gpx", "tcx"]),
  /** Each connected provider that takes rides, and how it took this one: "sent", "rejected" or "failed". */
  uploads: z.record(z.string(), z.string()),
});
export type RideImportAnswer = z.infer<typeof RideImportAnswer>;

// The baked level as content-addressed files under a versioned manifest (spec/composites/world-tiles.md).
export const WorldFileHash = z.string().regex(/^[0-9a-f]{64}$/);
/** `GET /api/world/manifest[?v=]`: each level path to the SHA-256 of its bytes, served at `/api/world/tiles/<hash>`. */
export const WorldManifest = z.object({
  version: z.number().int().positive(),
  level: z.string(),
  publishedAt: z.string(),
  files: z.record(z.string(), WorldFileHash),
  /** Each pack's id to its members as path and length, in the order the pack's bytes hold them. */
  packs: z.record(z.string(), z.array(z.tuple([z.string(), z.number().int().nonnegative()]))).optional(),
});
export type WorldManifest = z.infer<typeof WorldManifest>;

// Zephyr Ride's world as its server answers it: the routes everyone rides and the day's events (spec/composites/ride-events.md).

/** A segment along a route, in route metres from its start. */
export const WorldRouteSegment = z.object({ id: z.string(), name: z.string(), kind: z.string(), startM: z.number(), endM: z.number() });
/** A route of Aeolia's library, as the baked level holds it. */
export const WorldRoute = z.object({
  id: z.string(),
  name: z.string(),
  style: z.enum(["flats", "coast", "hills", "alpine", "classic"]),
  isLoop: z.boolean(),
  lengthM: z.number(),
  gainM: z.number(),
  isClassicClimb: z.boolean(),
  /** Route metres at the top of its last KOM, where a summit finish puts the line. */
  summitM: z.number().optional(),
  /** Heights at 49 even steps round a lap. */
  profile: z.array(z.number()),
  segments: z.array(WorldRouteSegment),
});
export type WorldRoute = z.infer<typeof WorldRoute>;
/** `GET /api/world/routes`: public, cached by content. */
export const WorldRoutes = z.object({ routes: z.array(WorldRoute) });
export type WorldRoutes = z.infer<typeof WorldRoutes>;
/** A classic climb behind one of Summit Isle's gates, its published figures and its classic route. */
export const WorldClimb = z.object({
  segmentID: z.string(),
  routeID: z.string(),
  name: z.string(),
  side: z.string(),
  country: z.string(),
  lengthKm: z.number(),
  gainM: z.number(),
  averagePct: z.number(),
  maxPct: z.number(),
});
export type WorldClimb = z.infer<typeof WorldClimb>;
/** `GET /api/world/climbs`: Summit Isle's gates in their order round the plaza, public and the same for everyone. */
export const WorldClimbs = z.object({ climbs: z.array(WorldClimb) });
export type WorldClimbs = z.infer<typeof WorldClimbs>;

/** `?day=YYYY-MM-DD&tz=<IANA zone>`: the calendar of that local day; today in the rider's zone by default. */
export const EventsQuery = z.object({ day: Day.optional(), tz: z.string().min(1).max(64).optional() });
export const RaceCategory = z.enum(["A", "B", "C", "D"]);
export const CalendarEvent = z.object({
  id: z.string(),
  kind: z.enum(["groupRide", "groupWorkout", "race"]),
  name: z.string(),
  start: z.string(),
  routeID: z.string(),
  routeName: z.string(),
  laps: z.number().int(),
  /** The group ride leader's W/kg band, `[low, high]`. */
  band: z.tuple([z.number(), z.number()]).optional(),
  leaderWattsPerKg: z.number().optional(),
  workoutID: z.string().optional(),
  /** A group workout riding the rider's own planned session. */
  sessionID: z.string().optional(),
  finish: z.enum(["line", "summit"]).optional(),
  isSummitFinish: z.boolean(),
  distanceM: z.number(),
  /** Riders signed up besides you. */
  fieldSize: z.number().int(),
  /** Who they are: `fieldSize` riders of the lobby's roster, the same for everyone. */
  field: z.array(z.object({
    id: z.number().int(),
    name: z.string(),
    country: z.string(),
    kg: z.number(),
    wattsPerKg: z.number(),
    build: z.number().int(),
    kit: z.number().int(),
    habit: z.enum(["steady", "sitsUp", "sprinter", "hanger", "hammer"]),
  })),
  penOpens: z.string(),
  closes: z.string(),
});
export type CalendarEvent = z.infer<typeof CalendarEvent>;
export const CalendarFit = z.object({
  eventID: z.string(),
  load: z
    .object({ minutes: z.number(), intensityFactor: z.number(), tss: z.number(), needsRecovery: z.boolean(), isHighIntensity: z.boolean() })
    .optional(),
  verdict: z.object({ kind: z.enum(["ridesSession", "standsIn", "offPlan"]), sessionID: z.string().optional() }),
  warnings: z.array(
    z.object({ kind: z.enum(["hardOnEasyDay", "restDay", "loadOff", "tomorrowEases"]), session: z.string().optional(), share: z.number().optional(), message: z.string() }),
  ),
});
export type CalendarFit = z.infer<typeof CalendarFit>;
/** `GET /api/world/events`: the day's events, the same for every rider and public. */
export const WorldEvents = z.object({ day: Day, events: z.array(CalendarEvent) });
export type WorldEvents = z.infer<typeof WorldEvents>;
/** `GET /api/events`: the day's events for the rider, how each fits their plan, the offers (event ids, best first), their category and sign-ups. */
export const EventDayAnswer = WorldEvents.extend({
  fits: z.array(CalendarFit),
  offers: z.array(z.string()),
  category: RaceCategory.optional(),
  signedUp: z.array(z.string()),
});
export type EventDayAnswer = z.infer<typeof EventDayAnswer>;
/** `POST /api/events/:id/signup`: the event the ride engine runs, with the seed its field is drawn from. */
export const EventSignupAnswer = z.object({ event: CalendarEvent, fieldSeed: z.number().int() });
export type EventSignupAnswer = z.infer<typeof EventSignupAnswer>;

export const ProgressRange = z.enum(["4w", "12w", "1y", "all"]);
export type ProgressRange = z.infer<typeof ProgressRange>;
/** `GET /api/world/lobby`: who rides on Aeolia right now, the same for everyone asking at the same moment. */
export const LobbyRider = z.object({
  id: z.number().int(),
  name: z.string(),
  country: z.string(),
  kg: z.number(),
  wattsPerKg: z.number(),
  build: z.number().int(),
  kit: z.number().int(),
  habit: z.enum(["steady", "sitsUp", "sprinter", "hanger", "hammer"]),
  routeID: z.string(),
  onAt: z.number().int(),
  offAt: z.number().int(),
  startFraction: z.number(),
  leader: z.number().int().nullable(),
  /** Riding their route the other way round. */
  reverse: z.boolean(),
});
export type LobbyRider = z.infer<typeof LobbyRider>;
export const LobbyPacer = z.object({
  id: z.number().int(),
  name: z.string(),
  country: z.string(),
  wattsPerKg: z.number(),
  routeID: z.string(),
  look: z.number().int(),
});
export type LobbyPacer = z.infer<typeof LobbyPacer>;
export const Lobby = z.object({
  at: z.number().int(),
  riding: z.number().int(),
  pacers: z.array(LobbyPacer),
  riders: z.array(LobbyRider),
});
export type Lobby = z.infer<typeof Lobby>;

/** `POST /api/world/kudos`: a thumbs-up to a rider; now and then they give one back a few seconds later. */
export const KudosRequest = z.object({ to: z.number().int() });
export const KudosAnswer = z.object({ back: z.object({ id: z.number().int(), inSeconds: z.number().int() }).nullable() });
export type KudosAnswer = z.infer<typeof KudosAnswer>;

export * from "./challenges";
export type * from "./views";
export type * from "./rideReport";
export * from "./garage";
export * from "./segments";
