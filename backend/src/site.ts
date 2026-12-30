import { type Env, frontendApiFromKey } from "./env";

/** The app's screens live under /app; their deep links fall back to its page and route client-side. */
const APP_BASE = "/app/";
const TURNSTILE = "https://challenges.cloudflare.com";
const CLERK_IMAGES = "https://img.clerk.com";
const POSTHOG = "https://eu.i.posthog.com";

export function isApi(pathname: string): boolean {
  return pathname === "/api" || pathname.startsWith("/api/");
}

/** Scripts from this origin, Clerk and Turnstile (Clerk's bot check); the API is same-origin. */
export function siteCsp(env: Env): string {
  const clerk = env.CLERK_PUBLISHABLE_KEY ? frontendApiFromKey(env.CLERK_PUBLISHABLE_KEY) : "";
  const extra = (list: string[]) => list.filter(Boolean).join(" ");
  return [
    "default-src 'self'",
    `script-src 'self' ${extra([clerk, TURNSTILE])}`,
    // Clerk injects its component styles at runtime.
    "style-src 'self' 'unsafe-inline'",
    `img-src 'self' data: blob: ${CLERK_IMAGES}`,
    "font-src 'self' data:",
    `connect-src 'self' ${extra([clerk, POSTHOG])}`,
    `frame-src ${TURNSTILE}`,
    "worker-src 'self' blob:",
    "object-src 'none'",
    "base-uri 'none'",
    "form-action 'self'",
    "frame-ancestors 'none'",
    "upgrade-insecure-requests",
  ].join("; ");
}

const HEADERS: Readonly<Record<string, string>> = {
  "x-content-type-options": "nosniff",
  "x-frame-options": "DENY",
  "referrer-policy": "no-referrer",
  "cross-origin-opener-policy": "same-origin",
  // Geolocation only for this origin: Settings' "Use my location" for the training area, rounded before it's sent.
  "permissions-policy": "camera=(), microphone=(), geolocation=(self), payment=()",
};

/** The landing page at `/`, the web app under `/app/`, with security headers on every response. */
export async function serveSite(request: Request, env: Env): Promise<Response> {
  if (!env.ASSETS) return new Response("Not found", { status: 404 });
  if (request.method !== "GET" && request.method !== "HEAD") return new Response("Method not allowed", { status: 405 });
  const url = new URL(request.url);
  let res = await env.ASSETS.fetch(request);
  if (res.status === 404 && url.pathname.startsWith(APP_BASE)) {
    res = await env.ASSETS.fetch(new Request(new URL(APP_BASE, url), request));
  }
  const out = new Response(res.body, res);
  out.headers.set("content-security-policy", siteCsp(env));
  for (const [name, value] of Object.entries(HEADERS)) out.headers.set(name, value);
  // Only the landing page belongs in search results.
  if (url.pathname === "/app" || url.pathname.startsWith(APP_BASE)) out.headers.set("x-robots-tag", "noindex");
  // Hashed asset names never change; the pages naming them always revalidate.
  out.headers.set("cache-control", url.pathname.startsWith("/assets/") ? "public, max-age=31536000, immutable" : "no-cache");
  return out;
}
