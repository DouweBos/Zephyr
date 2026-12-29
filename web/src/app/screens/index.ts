import type { ComponentType } from "react";
import type { RoutePattern } from "../lib/routes";
import { Placeholder } from "./Placeholder";
import { Onboarding } from "./Onboarding";
import { Plan } from "./Plan";
import { SessionDetail } from "./SessionDetail";
import { Shape } from "./Shape";
import { SignIn } from "./SignIn";
import { Today } from "./Today";

export const SCREENS: Record<RoutePattern, ComponentType> = {
  "/today": Today,
  "/plan": Plan,
  "/plan/shape": Shape,
  "/sessions/:id": SessionDetail,
  "/progress": Placeholder,
  "/progress/achievements": Placeholder,
  "/activities": Placeholder,
  "/activities/:id": Placeholder,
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
