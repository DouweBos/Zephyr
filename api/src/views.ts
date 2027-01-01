// Response shapes of the read routes the engine computes, built from the engine's own records so the backend's
// answers and the web's reads can't drift. Types only: nothing here runs.
import type {
  Achievement,
  Activity,
  ActivityTotals,
  BlockMilestone,
  CriticalPowerEstimate,
  CustomWorkout as EngineCustomWorkout,
  FitnessPoint,
  FitnessTrend,
  PlanBreak,
  TrainingBias,
  FormState,
  FTPPrediction,
  HealthMarkerKind,
  HealthReading,
  HourlyForecast,
  Level,
  PlannedSession,
  PowerCurve,
  PowerRecord,
  Progression,
  ProgressionAnswer,
  Readiness,
  RiderProfile,
  SwapOption,
  TrainingFocus,
  TrainingPlan,
  TrainingWeek,
  Verdict,
  WeatherVerdict,
  WorkoutCompliance,
  WorkoutPreview,
  ServedCatalog,
  ServedStep,
  ServedVariant,
  ServedWorkout,
  ServedZone,
  ZoneSeconds,
} from "@zephyr/engine";
import type { StrengthProgress } from "@zephyr/engine";
import type { ProgressRange } from "./index";

export type { Achievement, Activity, Verdict, WorkoutCompliance, FitnessPoint, PlannedSession as EngineSession, Progression, TrainingFocus, WorkoutPreview };
export type { ServedCatalog, ServedStep, ServedVariant, ServedWorkout, ServedZone };

/** A custom workout as the backend answers it: what the rider wrote, and the workout expanded (null if it no longer rides). */
export type CustomWorkoutView = EngineCustomWorkout & { template: ServedWorkout | null };

/** `GET /api/achievements`: the progression, the Garage's locks and the ride snapshot live progress is read off. */
export type AchievementsView = ProgressionAnswer;

/** How a ridden session went: compliance when the ride had power to judge, and what the week does about it. */
export interface SessionReviewView {
  sessionId: string;
  verdict: Verdict;
  compliance: WorkoutCompliance | null;
}

/**
 * `GET /api/activities/:id`: the activity with its streams, its session's review when it rode one, and its seconds per
 * power zone (at the rider's FTP) and heart-rate zone (at their threshold), empty without the stream.
 */
export type ActivityDetail = Activity & { review: SessionReviewView | null; zones: { power: ZoneSeconds; heartRate: ZoneSeconds } };

/** An activity without its per-second streams, as lists carry it. */
export type ActivityBrief = Omit<Activity, "streams">;

export interface WeatherSwapCard {
  sessionId: string;
  reason: string;
  verdict: WeatherVerdict;
  options: (SwapOption & { id: string })[];
}

/** `GET /api/today`. */
export interface TodayView {
  date: string;
  onboarded: boolean;
  readiness: (Readiness & { headline: string; advice: string }) | null;
  sessions: PlannedSession[];
  advice: {
    move: { sessionId: string; day: string | null; message: string } | null;
    addedLoad: { sessionId: string; templateId: string; extraMinutes: number; message: string } | null;
  };
  weather: WeatherSwapCard[];
  /** Each planned outdoor ride of the next four days the forecast reaches, with its window's verdict, fit to ride or not. */
  outlook: { sessionId: string; verdict: WeatherVerdict }[];
  /** The training area's forecast from this hour through the next day, for a ride's world riding today's weather. */
  forecast: HourlyForecast[];
  /** The training area's name, when the rider searched one, for the weather card. */
  areaName: string | null;
  block: BlockMilestone | null;
  week: (TrainingWeek & { plannedTSS: number; plannedMinutes: number }) | null;
  form: (FitnessPoint & { state: FormState; title: string; advice: string }) | null;
  ftp: number;
  level: Level;
  streak: number;
  comingUp: PlannedSession[];
  recent: ActivityBrief[];
  /** Fitness over the last four weeks, for the dashboard's line. */
  trend: FitnessTrend | null;
  /** Shape your training's nudges in force this week. */
  activeBias: TrainingBias | null;
  nudgeNotes: string[];
  ongoingBreak: PlanBreak | null;
  breakDays: string[];
  /** What Start offers with nothing planned today: a ride and, opted in to strength, a strength session, by template id. */
  unplanned: { rideTemplateId: string; strengthTemplateId: string | null };
  /** Each Health marker against the rider's baseline, from the daily summaries the iPhone sent; null with none on record. */
  health: Record<HealthMarkerKind, HealthReading> | null;
}

/** `GET /api/progress?range=`. */
export interface ProgressView {
  range: ProgressRange;
  fitness: FitnessPoint[];
  forecast: FitnessPoint[];
  trend: FitnessTrend | null;
  fatigueDays: number;
  /** The fatigue constant fitted to the rider's history, when there's enough of it. */
  fittedFatigueDays: number | null;
  powerCurve: PowerCurve;
  powerCurve90: PowerCurve;
  powerCurveAllTime: PowerCurve;
  riderProfile: RiderProfile;
  ftp: number;
  estimate: CriticalPowerEstimate;
  ftpHistory: { date: string; eftp: number }[];
  prediction: FTPPrediction | null;
  /** Twelve weeks: nine done, this one and two ahead. */
  weeklyLoad: { start: string; tss: number; plannedTSS: number }[];
  /** Weeks in a row ridden to at least three quarters of their plan. */
  weekStreak: number;
  totals: ActivityTotals;
  /** The dashboard's fixed windows, by days: 7, 28 and 365. */
  totalsByDays: Record<string, ActivityTotals>;
  zones: ZoneSeconds;
  zones28: ZoneSeconds;
  heartRateZones28: ZoneSeconds;
  bests: PowerRecord[];
  records28: PowerRecord[];
}

/** `GET /api/sample-plans`. */
/** `GET /api/strength`: each exercise's last sets, the next target in every session, and the recent sessions. */
export type StrengthView = StrengthProgress;

export interface SamplePlansView {
  hours: number;
  plans: { focus: TrainingFocus; plan: TrainingPlan }[];
}

/** `POST /api/workouts/import`: a draft for the builder, not yet saved. */
export interface WorkoutImportView {
  format: string;
  notes: string[];
  adjustedOpenSteps: boolean;
  workout: EngineCustomWorkout;
  preview: WorkoutPreview | null;
}

/** A refusal with the sentence the builder shows (400). */
export interface Refusal {
  error: "bad_request";
  reason: string;
}
