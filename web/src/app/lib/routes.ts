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
  "/library/strength/:sessionId",
  "/library/exercises/:exerciseId",
  "/library/:workoutId",
  "/ride",
  "/ride/:routeId",
  "/sample-plans",
  "/sample-plans/:id",
  "/connections",
  "/settings",
  "/onboarding",
  "/sign-in",
] as const;

export type RoutePattern = (typeof ROUTES)[number];

export interface Route {
  pattern: RoutePattern | null;
  params: Record<string, string>;
  /** The path inside /app, `/today`. */
  path: string;
  query: URLSearchParams;
}

/** The path inside /app, without trailing slashes; `/` for the app's root. */
export function innerPath(pathname: string): string {
  const path = pathname.startsWith(APP_BASE) ? pathname.slice(APP_BASE.length) : pathname;
  return path.replace(/\/+$/, "") || "/";
}

export function parseRoute(pathname: string, search = ""): Route {
  const path = innerPath(pathname);
  const parts = path.split("/");
  for (const route of ROUTES) {
    const pattern = route.split("/");
    if (pattern.length !== parts.length) continue;
    const params: Record<string, string> = {};
    if (
      pattern.every((p, i) => {
        if (p.startsWith(":")) {
          params[p.slice(1)] = decodeURIComponent(parts[i]!);
          return parts[i]!.length > 0;
        }
        return p === parts[i];
      })
    ) {
      return { pattern: route, params, path, query: new URLSearchParams(search) };
    }
  }
  return { pattern: null, params: {}, path, query: new URLSearchParams(search) };
}

/** The route pattern a path matches, `null` for none; patterns only, so telemetry never sees an id. */
export function matchRoute(pathname: string): RoutePattern | null {
  return parseRoute(pathname).pattern;
}

/** Signed out, only the read-only screens and sign-in open. */
const SIGNED_OUT: ReadonlySet<RoutePattern> = new Set([
  "/library",
  "/library/:workoutId",
  "/library/strength/:sessionId",
  "/library/exercises/:exerciseId",
  "/ride",
  "/ride/:routeId",
  "/sample-plans",
  "/sample-plans/:id",
  "/sign-in",
]);

export function allowedSignedOut(pattern: RoutePattern | null): boolean {
  return pattern !== null && SIGNED_OUT.has(pattern);
}
