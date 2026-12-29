/** The app lives under /app; every screen has a real path so links and reloads land on it. */
export const APP_BASE = "/app";

export const ROUTES = [
  "/today",
  "/plan",
  "/plan/shape",
  "/sessions/:id",
  "/progress",
  "/progress/achievements",
  "/activities",
  "/activities/:id",
  "/library",
  "/library/new",
  "/library/yours/:id",
  "/library/:workoutId",
  "/sample-plans",
  "/sample-plans/:id",
  "/connections",
  "/settings",
  "/onboarding",
  "/sign-in",
] as const;

/** The route pattern a path matches, `null` for none; patterns only, so telemetry never sees an id. */
export function matchRoute(pathname: string): (typeof ROUTES)[number] | null {
  const path = pathname.startsWith(APP_BASE) ? pathname.slice(APP_BASE.length) || "/" : pathname;
  const parts = path.replace(/\/+$/, "").split("/");
  for (const route of ROUTES) {
    const pattern = route.split("/");
    if (pattern.length === parts.length && pattern.every((p, i) => p.startsWith(":") || p === parts[i])) return route;
  }
  return null;
}
