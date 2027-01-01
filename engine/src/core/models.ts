// The engine's records, shaped exactly as ZephyrKit's Codable types encode them (JSONEncoder.zephyr), so the backend
// stores and serves what the apps decode and the parity goldens compare as plain JSON. Optional Swift properties are
// optional here and left out when nil, as Swift's encoder leaves them out.
import type { DayString, Instant } from "./calendar";

export type WorkoutCategory =
  | "recovery"
  | "endurance"
  | "tempo"
  | "sweetSpot"
  | "threshold"
  | "vo2max"
  | "anaerobic"
  | "sprint"
  | "torque"
  | "test";

export const WORKOUT_CATEGORIES: readonly WorkoutCategory[] = [
  "recovery",
  "endurance",
  "tempo",
  "sweetSpot",
  "threshold",
  "vo2max",
  "anaerobic",
  "sprint",
  "torque",
  "test",
];

export const CATEGORY_TITLES: Record<WorkoutCategory, string> = {
  recovery: "Recovery",
  endurance: "Endurance",
  tempo: "Tempo",
  sweetSpot: "Sweet Spot",
  threshold: "Threshold",
  vo2max: "VO2max",
  anaerobic: "Anaerobic",
  sprint: "Sprints",
  torque: "Torque",
  test: "Tests",
};

/** A hard day: the planner never puts two of them back to back. */
export function isKeyCategory(category: WorkoutCategory): boolean {
  return category !== "recovery" && category !== "endurance";
}

export type RideVariant = "outdoor" | "indoor";
export type StepKind = "warmup" | "steady" | "interval" | "recovery" | "cooldown" | "ramp";

export type FitnessTest =
  | "ramp"
  | "ftp20"
  | "criticalPower"
  | "anaerobic"
  | "aerobicDurability"
  | "anaerobicDurability"
  | "warmup";

export interface WorkoutCue {
  offsetSec: number;
  text: string;
}

/** One block of a workout. Power is a fraction of FTP; warm-ups, cool-downs and ramps run from low to high. */
export interface WorkoutStep {
  kind: StepKind;
  durationSec: number;
  powerLow: number;
  powerHigh: number;
  cadence?: number;
  allOut: boolean;
  freeRide: boolean;
  maxSustainable: boolean;
  cues: WorkoutCue[];
}

export interface WorkoutTemplate {
  id: string;
  name: string;
  category: WorkoutCategory;
  summary: string;
  steps: WorkoutStep[];
  family: string;
  test?: FitnessTest;
  isLongRide: boolean;
}

export type TrainingPhase = "base" | "build" | "recovery";

export type SessionKind =
  | { ride: { templateID: string; variant: RideVariant } }
  | { strength: { templateID: string } };

export type SessionStatus = "planned" | "completed" | "missed" | "skipped";
export type SwapKind = "indoor" | "strength" | "move" | "custom";

export interface SessionSwap {
  kind: SwapKind;
  groupID: string;
  originalKind: SessionKind;
  originalDate: Instant;
  originalTSS: number;
  originalMinutes: number;
  reason: string;
  at: Instant;
}

export interface PlannedSession {
  id: string;
  date: Instant;
  kind: SessionKind;
  plannedTSS: number;
  durationMinutes: number;
  status: SessionStatus;
  isKey: boolean;
  activityID?: string;
  swap?: SessionSwap;
  note?: string;
  nudgedHarder?: boolean;
}

export interface TrainingWeek {
  start: Instant;
  phase: TrainingPhase;
  cycle: number;
  weekInCycle: number;
  targetTSS: number;
  sessions: PlannedSession[];
  nudgeNotes?: string[];
}

export interface TrainingPlan {
  id: string;
  anchor: Instant;
  weeks: TrainingWeek[];
  updatedAt: Instant;
}

/** What a movement trains, grouping the library's exercises and offering substitutes of the same pattern. */
export type MovementPattern =
  | "squat"
  | "hinge"
  | "lunge"
  | "stepUp"
  | "horizontalPush"
  | "verticalPush"
  | "horizontalPull"
  | "verticalPull"
  | "carry"
  | "antiExtension"
  | "antiRotation"
  | "antiLateralFlexion"
  | "rotation"
  | "hip"
  | "calf"
  | "upperBack"
  | "grip"
  | "plyometric"
  | "mobility";
export type Equipment = "gym" | "home" | "none";
export type StrengthPhase = "foundation" | "maintenance" | "mobility";
/** What a session works, as the library filters it; the planner's staple is `wholeBody`. */
export type StrengthFocus = "wholeBody" | "lowerBody" | "upperBody" | "posteriorChain" | "power" | "core" | "mobility";

export interface ExerciseVariant {
  name: string;
  cue: string;
  isLoaded: boolean;
  /** Lifted with kettlebells, which come in 4 kg steps; absent, plates in a gym and dumbbells at home. */
  implement?: "kettlebell";
}

export interface Exercise {
  id: string;
  pattern: MovementPattern;
  variants: Partial<Record<Equipment, ExerciseVariant>>;
}

export interface StrengthPrescription {
  exerciseID: string;
  sets: number;
  reps: number;
  isTimed: boolean;
  rpe: number;
  restSec: number;
}

export interface StrengthSessionTemplate {
  id: string;
  name: string;
  phase: StrengthPhase;
  focus: StrengthFocus;
  summary: string;
  exercises: StrengthPrescription[];
  novice?: boolean;
  /** Written for this equipment only (bodyweight sessions); absent, it suits any. */
  equipment?: Equipment[];
}

export interface SetLog {
  id: string;
  reps: number;
  weightKg: number;
  rpe?: number;
  completed: boolean;
}

export interface ExerciseLog {
  exerciseID: string;
  /** For holds and carries each set's `reps` is seconds. */
  isTimed?: boolean;
  /** The rider skipped it: none of its sets count. */
  skipped?: boolean;
  /** The session's exercise this one stood in for. */
  replaces?: string;
  sets: SetLog[];
}

export interface StrengthLog {
  id: string;
  templateID: string;
  performedAt: Instant;
  durationMinutes: number;
  exercises: ExerciseLog[];
  notes: string;
  sessionRPE?: number;
  /** Where it was done, so progression compares like with like. */
  equipment?: Equipment;
  updatedAt: Instant;
}

/** Day keys `"1"` (Monday) to `"7"` (Sunday), as Swift encodes `[Weekday: Int]`. */
export type WeekdayMap<T> = Partial<Record<string, T>>;

export type TrainingFocus = "gettingStarted" | "comeback" | "allRound" | "climbing" | "sprint" | "endurance";
export type Sex = "female" | "male";

export function isOnRamp(focus: TrainingFocus): boolean {
  return focus === "gettingStarted" || focus === "comeback";
}

export interface Catalog {
  version: string;
  workouts: CatalogWorkout[];
  exercises: Exercise[];
  strengthSessions: StrengthSessionTemplate[];
}

export interface CatalogWorkout {
  id: string;
  name: string;
  category: WorkoutCategory;
  notation: string;
  summary: string;
  family?: string;
  test?: FitnessTest;
  longRide?: boolean;
  scales?: boolean;
}

export interface WeatherThresholds {
  /** 0–1. */
  maxRainChance: number;
  maxWindKph: number;
  minTempC: number;
  maxTempC: number;
}

export type BreakReason = "sick" | "injured" | "travelling";

/** A spell off the bike the rider checked in; `end` nil while it lasts. */
export interface PlanBreak {
  reason: BreakReason;
  start: Instant;
  end?: Instant;
}

export type ComebackBreak = "underAMonth" | "oneToThreeMonths" | "overThreeMonths";

export type HealthMarkerKind = "hrv" | "restingHeartRate" | "sleep";

export interface HealthMarker {
  kind: HealthMarkerKind;
  value: number;
  normalLow: number;
  normalHigh: number;
  status: "low" | "normal" | "high";
  deep?: number;
  rem?: number;
  source?: string;
  shortNights?: number;
}

export interface FTPPredictionRecord {
  made: DayString;
  target: DayString;
  eFTP: number;
  lowChange: number;
  highChange: number;
  fitnessChange: number;
  actualChange?: number;
}

export type NudgeFocus = "endurance" | "threshold" | "vo2max" | "anaerobic" | "strength";

export interface ZoneNudge {
  amount: number;
  intensity: number;
  until?: Instant;
}

/** The rider's nudges, keyed by focus, as Swift encodes `[NudgeFocus: ZoneNudge]`. */
export interface TrainingBias {
  nudges: Partial<Record<NudgeFocus, ZoneNudge>>;
}

export interface RPECalibrationRecord {
  scale: number;
  exponent: number;
  rides: number;
}

/** Everything the planner needs to know about the rider (AthleteProfile in Athlete.swift). */
export interface AthleteProfile {
  name: string;
  focus: TrainingFocus;
  weeklyHours: number;
  availability: WeekdayMap<number>;
  trainingTimes?: WeekdayMap<number>;
  equipment: Equipment;
  hasSmartTrainer: boolean;
  weightKg: number;
  sex?: Sex;
  ftpOverride?: number;
  ftpSetAt?: Instant;
  maxHeartRate: number;
  restingHeartRate: number;
  strengthPerWeek: number;
  weather: WeatherThresholds;
  plansTests?: boolean;
  thresholdHeartRateOverride?: number;
  fatigueDays?: number;
  checkIns?: Record<DayString, number>;
  breaks?: PlanBreak[];
  comebackBreak?: ComebackBreak;
  health?: Record<DayString, HealthMarker[]>;
  soreness?: Record<DayString, number>;
  ftpPredictions?: FTPPredictionRecord[];
  maxSustainableFamilies?: string[];
  rpeCalibration?: RPECalibrationRecord;
  /** The Garage look; the engine carries it through untouched. */
  look?: unknown;
  trainingBias?: TrainingBias;
  trainsLimiter?: boolean;
  limiterFocus?: NudgeFocus;
  limiterUntil?: Instant;
  limiterEnded?: boolean;
  updatedAt: Instant;
}

export const DEFAULT_AVAILABILITY: WeekdayMap<number> = { "1": 0, "2": 75, "3": 60, "4": 75, "5": 45, "6": 180, "7": 150 };

/** Minutes available on an ISO weekday (1 Monday … 7 Sunday). */
export function minutesOn(profile: AthleteProfile, weekday: number): number {
  return profile.availability[String(weekday)] ?? 0;
}

export type ActivitySourceKind = "strava" | "garmin" | "zwift" | "intervals" | "zephyr" | "manual";
export type Sport = "ride" | "virtualRide" | "strength" | "other";
export const isRideSport = (sport: Sport): boolean => sport === "ride" || sport === "virtualRide";

export interface ActivityStreams {
  time: number[];
  power?: number[];
  heartRate?: number[];
  cadence?: number[];
  latlng?: number[][];
  distance?: number[];
  altitude?: number[];
}

export interface Lap {
  startSec: number;
  durationSec: number;
  avgPower?: number;
  avgHeartRate?: number;
}

/** How a Zephyr Ride event went; the engine reads its kind and name. */
export interface EventResultRecord {
  eventID: string;
  kind: "race" | "groupRide" | "groupWorkout" | string;
  name: string;
  /** Set on the device's own result: shown, never rewarded, until the server's result replaces it. */
  provisional?: boolean;
  [key: string]: unknown;
}

/** One completed workout, from any source, in one shape (Activity.swift). */
export interface Activity {
  id: string;
  source: ActivitySourceKind;
  externalId?: string;
  name: string;
  sport: Sport;
  startDate: Instant;
  durationSec: number;
  movingSec?: number;
  distanceM?: number;
  elevationM?: number;
  avgPower?: number;
  normalizedPower?: number;
  avgHeartRate?: number;
  maxHeartRate?: number;
  avgCadence?: number;
  kilojoules?: number;
  streams?: ActivityStreams;
  laps: Lap[];
  tss?: number;
  /** Best average power per duration in seconds, keys as strings ("60"), as Swift encodes `[Int: Double]`. */
  meanMax?: Record<string, number>;
  strength?: StrengthLog;
  plannedSessionID?: string;
  segmentEfforts?: unknown[];
  sessionTSS?: number;
  compliance?: unknown;
  routeID?: string;
  /** Route metres the ride started at: the device's claim, kept only when its heights agree (engine/src/ride). */
  routeStartM?: number;
  workoutID?: string;
  /** The Garage frame and wheels it was ridden on: the device's claim, kept only for items the rider owned. */
  bike?: { frame: string; wheels: string };
  eventResult?: EventResultRecord;
  gearChanges?: { second: number; gear: number }[];
  powerSource?: string;
  devices?: unknown[];
  sessionRPE?: number;
  /** Who sees the ride, as the rider saved it (Zephyr Ride's save step); unset is public. */
  visibility?: "public" | "private";
  /** The gallery stills the rider kept, as their moments; the pictures stay on the device. */
  stills?: unknown[];
  /** The GPS track thinned to a few hundred [lat, lon] points, kept by the backend for maps in place of `latlng`. */
  track?: number[][];
}

export function hasPower(activity: Activity): boolean {
  return (activity.streams?.power?.length ?? 0) > 0 || activity.avgPower !== undefined || activity.meanMax !== undefined;
}

export type { DayString, Instant };
