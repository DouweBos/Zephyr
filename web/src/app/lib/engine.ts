// The engine's pure helpers the web reads the served catalog and plan with: names, steps, load and the .zwo text.
// Deep imports keep the planner, world and bundled catalog out of the bundle; the backend still does all planning.
export { Library } from "@zephyr/engine/src/library/library";
export { stepsFor, durationSec, intensityFactor, tss } from "@zephyr/engine/src/library/workout";
export { customTemplate, kindTitle } from "@zephyr/engine/src/library/classify";
export { templateZoneSeconds } from "@zephyr/engine/src/library/preview";
export { target, isRamp } from "@zephyr/engine/src/library/notation";
export { powerZone, POWER_ZONES } from "@zephyr/engine/src/metrics/zones";
export { CATEGORY_TITLES, WORKOUT_CATEGORIES } from "@zephyr/engine/src/core/models";
export { zwoXML } from "@zephyr/engine/src/delivery/plannedWorkout";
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
  Catalog,
  NudgeFocus,
  PlannedSession,
  RideVariant,
  SessionKind,
  TrainingBias,
  TrainingFocus,
  TrainingPlan,
  TrainingWeek,
  WorkoutCategory,
  WorkoutStep,
  WorkoutTemplate,
  StrengthSessionTemplate,
  Equipment,
  ZoneNudge,
} from "@zephyr/engine/src/core/models";
export { SERIES_INFO, seriesKinds, seriesPoints, seriesSummary, type SeriesKind } from "@zephyr/engine/src/metrics/activitySeries";
export { DIMENSION_INFO, RIDER_TYPE_INFO, PROFILE_CONFIDENCE_TITLES } from "@zephyr/engine/src/metrics/riderProfile";
