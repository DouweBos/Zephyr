import { authenticate } from "./auth";
import { getCatalog } from "./catalog";
import type { Ctx, WaitUntil } from "./context";
import type { Env } from "./env";
import { getFit, putFit } from "./fit";
import { errorResponse, HttpError, json } from "./http";
import {
  authorize,
  backfillRides,
  callback,
  disconnectProvider,
  listProviders,
  providerActivities,
  providerConfig,
  pushWorkouts,
  syncCalendar,
  webhook,
} from "./providers/routes";
import { pushActivity, pushNotify, registerToken, unregisterToken } from "./push";
import { clientIp, enforce, type Limit, LIMITS } from "./ratelimit";
import { deleteRoute, getRoute, listRoutes, putRoute } from "./importedRoutes";
import { getSync, putSync } from "./sync";

type Handler = (ctx: Ctx) => Promise<Response>;

interface Route {
  method: string;
  pattern: RegExp;
  handler: Handler;
  /** Bearer-authenticated and limited per user; otherwise limited per IP with `ipLimit`. */
  auth: boolean;
  ipLimit?: [name: string, limit: Limit];
}

const PUBLIC: [string, Limit] = ["public", LIMITS.publicPerIp];
const HOOKS: [string, Limit] = ["webhook", LIMITS.webhookPerIp];

const ROUTES: Route[] = [
  { method: "GET", pattern: /^\/v1\/config$/, handler: config, auth: false, ipLimit: PUBLIC },
  { method: "GET", pattern: /^\/v1\/catalog$/, handler: getCatalog, auth: false, ipLimit: PUBLIC },
  { method: "GET", pattern: /^\/v1\/me$/, handler: me, auth: true },
  { method: "PUT", pattern: /^\/v1\/sync$/, handler: putSync, auth: true },
  { method: "GET", pattern: /^\/v1\/sync$/, handler: getSync, auth: true },
  { method: "PUT", pattern: /^\/v1\/fit\/([^/]+)$/, handler: putFit, auth: true },
  { method: "GET", pattern: /^\/v1\/fit\/([^/]+)$/, handler: getFit, auth: true },
  { method: "GET", pattern: /^\/v1\/routes$/, handler: listRoutes, auth: true },
  { method: "PUT", pattern: /^\/v1\/routes\/([^/]+)$/, handler: putRoute, auth: true },
  { method: "GET", pattern: /^\/v1\/routes\/([^/]+)$/, handler: getRoute, auth: true },
  { method: "DELETE", pattern: /^\/v1\/routes\/([^/]+)$/, handler: deleteRoute, auth: true },
  { method: "GET", pattern: /^\/v1\/providers$/, handler: listProviders, auth: true },
  { method: "POST", pattern: /^\/v1\/providers\/([a-z]+)\/authorize$/, handler: authorize, auth: true },
  { method: "DELETE", pattern: /^\/v1\/providers\/([a-z]+)$/, handler: disconnectProvider, auth: true },
  { method: "GET", pattern: /^\/v1\/providers\/([a-z]+)\/activities$/, handler: providerActivities, auth: true },
  { method: "POST", pattern: /^\/v1\/providers\/([a-z]+)\/workouts$/, handler: pushWorkouts, auth: true },
  { method: "PUT", pattern: /^\/v1\/providers\/([a-z]+)\/calendar$/, handler: syncCalendar, auth: true },
  { method: "POST", pattern: /^\/v1\/providers\/([a-z]+)\/backfill$/, handler: backfillRides, auth: true },
  { method: "POST", pattern: /^\/v1\/push\/tokens$/, handler: registerToken, auth: true },
  { method: "DELETE", pattern: /^\/v1\/push\/tokens\/([0-9a-fA-F]+)$/, handler: unregisterToken, auth: true },
  { method: "POST", pattern: /^\/v1\/push\/activity$/, handler: pushActivity, auth: true },
  { method: "POST", pattern: /^\/v1\/push\/notify$/, handler: pushNotify, auth: true },
  { method: "GET", pattern: /^\/oauth\/([a-z]+)\/callback$/, handler: callback, auth: false, ipLimit: PUBLIC },
  { method: "GET", pattern: /^\/webhooks\/([a-z]+)$/, handler: webhook, auth: false, ipLimit: HOOKS },
  { method: "POST", pattern: /^\/webhooks\/([a-z]+)$/, handler: webhook, auth: false, ipLimit: HOOKS },
];

async function config(ctx: Ctx): Promise<Response> {
  return json({ clerkPublishableKey: ctx.env.CLERK_PUBLISHABLE_KEY ?? "", providers: providerConfig() });
}

async function me(ctx: Ctx): Promise<Response> {
  const row = await ctx.env.DB.prepare("SELECT created_at FROM users WHERE id = ?")
    .bind(ctx.userId)
    .first<{ created_at: number }>();
  return json({ userId: ctx.userId, createdAt: row?.created_at ?? ctx.now });
}

export async function handleRequest(request: Request, env: Env, waitUntil: WaitUntil): Promise<Response> {
  const url = new URL(request.url);
  const now = Date.now();
  try {
    const matches = ROUTES.filter((r) => r.pattern.test(url.pathname));
    if (matches.length === 0) throw new HttpError("not_found");
    const route = matches.find((r) => r.method === request.method);
    if (!route) return json({ error: "bad_request" }, 405);
    const params = (url.pathname.match(route.pattern) ?? []).slice(1);
    const ctx: Ctx = { request, env, url, now, waitUntil, userId: "", params };
    if (route.auth) {
      ctx.userId = await authenticate(request, env, url);
      await enforce(env.KV, "user", ctx.userId, LIMITS.perUser, now);
      await env.DB.prepare("INSERT INTO users (id, created_at) VALUES (?, ?) ON CONFLICT(id) DO NOTHING")
        .bind(ctx.userId, now)
        .run();
    } else if (route.ipLimit) {
      const [name, limit] = route.ipLimit;
      await enforce(env.KV, name, clientIp(request), limit, now);
    }
    return await route.handler(ctx);
  } catch (err) {
    if (err instanceof HttpError) {
      if (err.status >= 500) console.error(err.message);
      return errorResponse(err);
    }
    console.error("unhandled", err);
    return errorResponse(new HttpError("internal"));
  }
}
