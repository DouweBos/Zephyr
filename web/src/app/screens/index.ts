import type { ComponentType } from "react";
import type { RoutePattern } from "../lib/routes";
import { Placeholder } from "./Placeholder";
import { Achievements } from "./Achievements";
import { Activities, ActivityDetail } from "./Activities";
import { Onboarding } from "./Onboarding";
import { Plan } from "./Plan";
import { Progress } from "./Progress";
import { SessionDetail } from "./SessionDetail";
import { Shape } from "./Shape";
import { SignIn } from "./SignIn";
import { Today } from "./Today";

export const SCREENS: Record<RoutePattern, ComponentType> = {
  "/today": Today,
  "/plan": Plan,
  "/plan/shape": Shape,
  "/sessions/:id": SessionDetail,
  "/progress": Progress,
  "/progress/achievements": Achievements,
  "/activities": Activities,
  "/activities/:id": ActivityDetail,
  "/library": Placeholder,
  "/library/new": Placeholder,
  "/library/yours/:id": Placeholder,
  "/library/:workoutId": Placeholder,
  "/sample-plans": Placeholder,
  "/sample-plans/:id": Placeholder,
  "/connections": Placeholder,
  "/settings": Placeholder,
  "/onboarding": Onboarding,
  "/sign-in": SignIn,
};
