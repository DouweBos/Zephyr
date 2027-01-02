// The training engine: pure functions, ported from ZephyrKit spec by spec (spec/engine/). No clock, no I/O.
import catalogJson from "../catalog/catalog.json";
import type { Catalog } from "./core/models";
import { Library } from "./library/library";

/** Recorded on every plan revision, so a bug report can name the engine that made it. */
export const ENGINE_VERSION = "0.1.0";

export const catalog: Catalog = catalogJson as Catalog;

let shared: Library | undefined;

/** The library built from the bundled catalog; `new Library(bundledLibrary())` shares its parsed catalog to register a rider's own workouts. */
export function bundledLibrary(): Library {
  shared ??= new Library(catalog);
  return shared;
}

export * from "./core/calendar";
export * from "./core/context";
export * from "./core/models";
export * from "./library/blocks";
export * from "./library/breakdown";
export * from "./library/classify";
export * from "./library/library";
export * from "./library/notation";
export * from "./library/strength";
export * from "./library/strengthProgression";
export * from "./library/workout";
export * from "./metrics/zones";
export * from "./metrics/criticalPower";
export * from "./metrics/fitness";
export * from "./metrics/fitnessTest";
export * from "./metrics/load";
export * from "./metrics/powerCurve";
export * from "./metrics/health";
export * from "./metrics/readiness";
export * from "./metrics/fatigueFit";
export * from "./metrics/ftpPrediction";
export * from "./metrics/rpeCalibration";
export * from "./metrics/activitySeries";
export * from "./metrics/riderProfile";
export * from "./metrics/summary";
export * from "./metrics/rideReport";
export * from "./delivery/plannedWorkout";
export * from "./delivery/calendarEvents";
export * from "./library/compliance";
export * from "./library/importedCompliance";
export * from "./library/courseFileReader";
export * from "./library/fitDecoder";
export * from "./library/fitActivityReader";
export * from "./library/fitWorkoutReader";
export * from "./library/importPieces";
export * from "./library/preview";
export * from "./library/served";
export * from "./library/workoutImport";
export * from "./library/xml";
export * from "./library/zwoReader";
export * from "./library/text";
export * from "./events/world";
export * from "./events/physics";
export * from "./events/rideEvent";
export * from "./events/schedule";
export * from "./events/load";
export * from "./events/planner";
export * from "./events/calendar";
export * from "./progress/level";
export * from "./progress/xp";
export * from "./progress/garage";
export * from "./progress/streak";
export * from "./progress/achievements";
export * from "./progress/progression";
export * from "./progress/snapshot";
export * from "./progress/equipment";
export * from "./ride/route";
export * from "./ride/segments";
export * from "./ride/judge";
export * from "./planning/bias";
export * from "./planning/breaks";
export * from "./planning/customSwap";
export * from "./planning/dayChanges";
export * from "./planning/durability";
export * from "./planning/edits";
export * from "./planning/generator";
export * from "./planning/milestone";
export * from "./planning/nudges";
export * from "./planning/orchestration";
export * from "./planning/periodization";
export * from "./planning/plan";
export * from "./planning/undo";
export * from "./planning/sessionActions";
export * from "./planning/planChoice";
export * from "./planning/profile";
export * from "./planning/readinessAdvice";
export * from "./planning/replanner";
export * from "./planning/strengthSelection";
export * from "./planning/suggester";
export * from "./planning/weekPlanner";
export * from "./weather/forecast";
export * from "./weather/swaps";
export * from "./world/people";
export * from "./world/lobby";
export * from "./world/routes";
export * from "./world/field";
export * from "./world/challenges";
export * from "./world/challengeProgress";
export * from "./world/segmentEfforts";
export * from "./world/segmentBoard";
