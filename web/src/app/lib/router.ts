// The URL is the one source of truth for the screen showing: real paths under /app on the History API.
import { useSyncExternalStore } from "react";
import { APP_BASE, parseRoute, type Route } from "./routes";

const listeners = new Set<() => void>();
let cached: { key: string; route: Route } | null = null;

function notify(): void {
  for (const l of listeners) l();
}

if (typeof window !== "undefined") window.addEventListener("popstate", notify);

export function currentRoute(): Route {
  const key = window.location.pathname + window.location.search;
  if (cached?.key !== key) cached = { key, route: parseRoute(window.location.pathname, window.location.search) };
  return cached.route;
}

/** `/today` → `/app/today`. */
export function href(path: string): string {
  return `${APP_BASE}${path.startsWith("/") ? path : `/${path}`}`;
}

export function navigate(path: string, opts: { replace?: boolean } = {}): void {
  const target = href(path);
  if (target === window.location.pathname + window.location.search) return;
  if (opts.replace) window.history.replaceState(null, "", target);
  else window.history.pushState(null, "", target);
  window.scrollTo?.(0, 0);
  notify();
}

/** Back within the app when there's history, else to `fallback`. */
export function goBack(fallback: string): void {
  if (window.history.length > 1 && document.referrer.includes(window.location.host)) window.history.back();
  else navigate(fallback);
}

function subscribe(cb: () => void): () => void {
  listeners.add(cb);
  return () => listeners.delete(cb);
}

export function useRoute(): Route {
  return useSyncExternalStore(subscribe, currentRoute, currentRoute);
}
