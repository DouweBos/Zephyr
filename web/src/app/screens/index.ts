import type { ComponentType } from "react";
import type { RoutePattern } from "../lib/routes";
import { Placeholder } from "./Placeholder";
import { Onboarding } from "./Onboarding";
import { SignIn } from "./SignIn";
import { Today } from "./Today";

export const SCREENS: Record<RoutePattern, ComponentType> = {
  "/today": Today,
  "/plan": Placeholder,
  "/plan/shape": Placeholder,
  "/sessions/:id": Placeholder,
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
