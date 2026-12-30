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
  FormState,
  FTPPrediction,
  Level,
  PlannedSession,
  PowerCurve,
  PowerRecord,
  Progression,
  Readiness,
  RiderProfile,
  SwapOption,
  TrainingFocus,
  TrainingPlan,
  TrainingWeek,
  WeatherVerdict,
  WorkoutPreview,
  ZoneSeconds,
} from "@zephyr/engine";
import type { ProgressRange } from "./index";

export type { Achievement, Activity, FitnessPoint, PlannedSession as EngineSession, Progression, TrainingFocus, WorkoutPreview };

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
  block: BlockMilestone | null;
  week: (TrainingWeek & { plannedTSS: number; plannedMinutes: number }) | null;
  form: (FitnessPoint & { state: FormState; title: string; advice: string }) | null;
  ftp: number;
  level: Level;
  streak: number;
  comingUp: PlannedSession[];
  recent: ActivityBrief[];
}

/** `GET /api/progress?range=`. */
export interface ProgressView {
  range: ProgressRange;
  fitness: FitnessPoint[];
  forecast: FitnessPoint[];
  powerCurve: PowerCurve;
  riderProfile: RiderProfile;
  ftp: number;
  estimate: CriticalPowerEstimate;
  prediction: FTPPrediction | null;
  weeklyLoad: { start: string; tss: number; plannedTSS: number }[];
  totals: ActivityTotals;
  zones: ZoneSeconds;
  bests: PowerRecord[];
}

/** `GET /api/sample-plans`. */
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
