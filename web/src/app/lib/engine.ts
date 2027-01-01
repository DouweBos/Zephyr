// The engine's types and display tables the web reads the plan with, and the live zone of the ride's HUD. Workouts
// come expanded from the backend (lib/library.ts); nothing here scores one.
// Deep imports keep the planner, world and bundled catalog out of the bundle; the backend still does all planning.
export { powerZone } from "@zephyr/engine/src/metrics/zones";
export { CATEGORY_TITLES, WORKOUT_CATEGORIES } from "@zephyr/engine/src/core/models";
export {
  NUDGE_FOCUSES,
  NUDGE_TITLES,
  amountRange,
  amountLabel,
  intensityLabel,
  focusHasIntensity,
  makeBias,
  biasAmount,
  biasIntensity,
  focusPhrase,
} from "@zephyr/engine/src/planning/bias";
export type {
  NudgeFocus,
  PlannedSession,
  SessionKind,
  TrainingBias,
  TrainingFocus,
  TrainingPlan,
  TrainingWeek,
  StrengthSessionTemplate,
  Equipment,
  Exercise,
  ExerciseVariant,
  MovementPattern,
  StrengthFocus,
  StrengthPhase,
  StrengthPrescription,
  ZoneNudge,
} from "@zephyr/engine/src/core/models";
export { SERIES_INFO, seriesKinds, seriesPoints, seriesSummary, type SeriesKind } from "@zephyr/engine/src/metrics/activitySeries";
export { DIMENSION_INFO, RIDER_TYPE_INFO, PROFILE_CONFIDENCE_TITLES } from "@zephyr/engine/src/metrics/riderProfile";
// The week's community challenges worked out from the clock, for the ride page offline.
export { challengesAt } from "@zephyr/engine/src/world/challenges";
