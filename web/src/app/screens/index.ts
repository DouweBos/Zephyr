import type { ComponentType } from "react";
import type { RoutePattern } from "../lib/routes";
import { Achievements } from "./Achievements";
import { Activities } from "./Activities";
import { ActivityDetail } from "./ActivityDetail";
import { Connections } from "./Connections";
import { Library } from "./Library";
import { Onboarding } from "./Onboarding";
import { Plan } from "./Plan";
import { Progress } from "./Progress";
import { RideRoutes } from "../ride/RideRoutes";
import { RideScreen } from "../ride/RideScreen";
import { SamplePlanDetail, SamplePlans } from "./SamplePlans";
import { SessionDetail } from "./SessionDetail";
import { Shape } from "./Shape";
import { Settings } from "./Settings";
import { SignIn } from "./SignIn";
import { StrengthExerciseDetail, StrengthSessionDetail } from "./StrengthDetail";
import { Today } from "./Today";
import { WorkoutBuilder } from "./WorkoutBuilder";
import { WorkoutDetail } from "./WorkoutDetail";

export const SCREENS: Record<RoutePattern, ComponentType> = {
  "/today": Today,
  "/plan": Plan,
  "/plan/shape": Shape,
  "/sessions/:id": SessionDetail,
  "/progress": Progress,
  "/progress/achievements": Achievements,
  "/activities": Activities,
  "/activities/:id": ActivityDetail,
  "/library": Library,
  "/library/new": WorkoutBuilder,
  "/library/yours/:id": WorkoutBuilder,
  "/library/strength/:sessionId": StrengthSessionDetail,
  "/library/exercises/:exerciseId": StrengthExerciseDetail,
  "/library/:workoutId": WorkoutDetail,
  "/ride": RideRoutes,
  "/ride/:routeId": RideScreen,
  "/sample-plans": SamplePlans,
  "/sample-plans/:id": SamplePlanDetail,
  "/connections": Connections,
  "/settings": Settings,
  "/onboarding": Onboarding,
  "/sign-in": SignIn,
};
