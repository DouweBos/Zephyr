import { authenticate } from "./auth";
import { getCatalog } from "./catalog";
import { getChallenges, getWorldChallenges, postChallengeJoin } from "./challenges";
import { postGarageBuy } from "./garage";
import type { Ctx, WaitUntil } from "./context";
import type { Env } from "./env";
import { getFit, putFit } from "./fit";
import { errorResponse, HttpError, json } from "./http";
import {
  authorize,
  backfillRides,
  callback,
  disconnectProvider,
  importProviderRides,
  listProviders,
  providerActivities,
  providerConfig,
  webhook,
} from "./providers/routes";
import { getDelivery, getPlanCalendarEvents, patchDelivery, planCalendar, planZwo, sendPlan, workoutZwo } from "./providers/delivery";
import { searchPlaces } from "./planning/places";
import { importRideFile } from "./planning/rideImport";
import { pushActivity, pushNotify, registerToken, unregisterToken } from "./push";
import { clientIp, enforce, type Limit, LIMITS } from "./ratelimit";
import { deleteRoute, getRoute, listRoutes, putRoute } from "./importedRoutes";
import { getSegments } from "./segments";
import { getWorldManifest, getWorldPack, getWorldTile } from "./worldTiles";
import { getEvents, getLobby, getWorldClimbs, getWorldEvents, getWorldRoutes, postEventSignup, postKudos } from "./world";
import {
  deleteActivity,
  getActivity,
  getChanges,
  getPlan,
  getProfile,
  listActivities,
  patchProfile,
  rateActivity,
  postCheckin,
  postOnboarding,
  postPlanOps,
  putActivity,
  deleteHealthDays,
  putHealthDays,
  putStrength,
} from "./planning/routes";
import { getAchievements, getProgress, getSamplePlans, getStrength, getToday } from "./planning/views";
import { postRideReport } from "./planning/rideReport";
import { deleteWorkout, getWorkout, importWorkoutFile, listWorkouts, previewDraft, previewSwap, putWorkout } from "./planning/workouts";

export type Handler = (ctx: Ctx) => Promise<Response>;

export interface Route {
  method: string;
  pattern: RegExp;
  handler: Handler;
  /** Bearer-authenticated and limited per user; otherwise limited per IP with `ipLimit`. */
  auth: boolean;
  ipLimit?: [name: string, limit: Limit];
}

const PUBLIC: [string, Limit] = ["public", LIMITS.publicPerIp];
const HOOKS: [string, Limit] = ["webhook", LIMITS.webhookPerIp];

export const ROUTES: Route[] = [
  { method: "GET", pattern: /^\/api\/config$/, handler: config, auth: false, ipLimit: PUBLIC },
  { method: "GET", pattern: /^\/api\/catalog$/, handler: getCatalog, auth: false, ipLimit: PUBLIC },
  // Aeolia's lobby: who rides now, and thumbs-ups between riders (spec/engine/ride-simulation.md).
  { method: "GET", pattern: /^\/api\/world\/lobby$/, handler: getLobby, auth: false, ipLimit: PUBLIC },
  { method: "POST", pattern: /^\/api\/world\/kudos$/, handler: postKudos, auth: true },
  // Your segment bests with their traces, for the ride's ghosts (spec/composites/segment-ghost.md).
  { method: "GET", pattern: /^\/api\/world\/segments$/, handler: getSegments, auth: true },
  { method: "GET", pattern: /^\/api\/me$/, handler: me, auth: true },
  // Zephyr Ride's world as its server answers it: routes and the day's events for everyone, sign-ups per rider.
  // The level by hash under a versioned manifest; tiles and packs have no IP limit (a route asks for hundreds) and are edge-cached.
  { method: "GET", pattern: /^\/api\/world\/manifest$/, handler: getWorldManifest, auth: false, ipLimit: PUBLIC },
  { method: "GET", pattern: /^\/api\/world\/tiles\/([^/]+)$/, handler: getWorldTile, auth: false },
  { method: "GET", pattern: /^\/api\/world\/packs\/([^/]+)$/, handler: getWorldPack, auth: false },
  { method: "GET", pattern: /^\/api\/world\/routes$/, handler: getWorldRoutes, auth: false, ipLimit: PUBLIC },
  { method: "GET", pattern: /^\/api\/world\/climbs$/, handler: getWorldClimbs, auth: false, ipLimit: PUBLIC },
  { method: "GET", pattern: /^\/api\/world\/events$/, handler: getWorldEvents, auth: false, ipLimit: PUBLIC },
  { method: "GET", pattern: /^\/api\/events$/, handler: getEvents, auth: true },
  { method: "POST", pattern: /^\/api\/events\/([^/]+)\/signup$/, handler: postEventSignup, auth: true },
  // Community challenges: the week's three for everyone, each rider's progress and joining.
  { method: "GET", pattern: /^\/api\/world\/challenges$/, handler: getWorldChallenges, auth: false, ipLimit: PUBLIC },
  { method: "GET", pattern: /^\/api\/challenges$/, handler: getChallenges, auth: true },
  { method: "POST", pattern: /^\/api\/challenges\/([^/]+)\/join$/, handler: postChallengeJoin, auth: true },
  // The Garage's shop: frames, wheels and kit bought with drops (spec/engine/equipment.md).
  { method: "POST", pattern: /^\/api\/garage\/buy$/, handler: postGarageBuy, auth: true },
  // The planning model on the engine (spec/composites/backend.md).
  { method: "GET", pattern: /^\/api\/sample-plans$/, handler: getSamplePlans, auth: false, ipLimit: PUBLIC },
  { method: "GET", pattern: /^\/api\/profile$/, handler: getProfile, auth: true },
  { method: "PATCH", pattern: /^\/api\/profile$/, handler: patchProfile, auth: true },
  { method: "POST", pattern: /^\/api\/onboarding$/, handler: postOnboarding, auth: true },
  { method: "GET", pattern: /^\/api\/plan$/, handler: getPlan, auth: true },
  { method: "POST", pattern: /^\/api\/plan\/ops$/, handler: postPlanOps, auth: true },
  { method: "POST", pattern: /^\/api\/plan\/preview$/, handler: previewSwap, auth: true },
  { method: "POST", pattern: /^\/api\/plan\/send$/, handler: sendPlan, auth: true },
  { method: "GET", pattern: /^\/api\/plan\/calendar$/, handler: getPlanCalendarEvents, auth: true },
  { method: "PUT", pattern: /^\/api\/plan\/calendar\/([a-z]+)$/, handler: planCalendar, auth: true },
  { method: "GET", pattern: /^\/api\/plan\/zwo$/, handler: planZwo, auth: true },
  { method: "GET", pattern: /^\/api\/delivery$/, handler: getDelivery, auth: true },
  { method: "PATCH", pattern: /^\/api\/delivery$/, handler: patchDelivery, auth: true },
  { method: "GET", pattern: /^\/api\/places$/, handler: searchPlaces, auth: true },
  { method: "GET", pattern: /^\/api\/today$/, handler: getToday, auth: true },
  { method: "POST", pattern: /^\/api\/checkins$/, handler: postCheckin, auth: true },
  { method: "GET", pattern: /^\/api\/progress$/, handler: getProgress, auth: true },
  { method: "GET", pattern: /^\/api\/achievements$/, handler: getAchievements, auth: true },
  { method: "GET", pattern: /^\/api\/strength$/, handler: getStrength, auth: true },
  { method: "GET", pattern: /^\/api\/activities$/, handler: listActivities, auth: true },
  { method: "POST", pattern: /^\/api\/activities\/import$/, handler: importRideFile, auth: true },
  { method: "GET", pattern: /^\/api\/activities\/([^/]+)$/, handler: getActivity, auth: true },
  { method: "PUT", pattern: /^\/api\/activities\/([^/]+)$/, handler: putActivity, auth: true },
  { method: "PATCH", pattern: /^\/api\/activities\/([^/]+)$/, handler: rateActivity, auth: true },
  { method: "DELETE", pattern: /^\/api\/activities\/([^/]+)$/, handler: deleteActivity, auth: true },
  { method: "POST", pattern: /^\/api\/ride-report$/, handler: postRideReport, auth: true },
  { method: "PUT", pattern: /^\/api\/strength\/([^/]+)$/, handler: putStrength, auth: true },
  { method: "POST", pattern: /^\/api\/workouts\/import$/, handler: importWorkoutFile, auth: true },
  { method: "POST", pattern: /^\/api\/workouts\/preview$/, handler: previewDraft, auth: true },
  { method: "GET", pattern: /^\/api\/workouts$/, handler: listWorkouts, auth: true },
  { method: "GET", pattern: /^\/api\/workouts\/([^/]+)\/zwo$/, handler: workoutZwo, auth: true },
  { method: "GET", pattern: /^\/api\/workouts\/(custom-[^/]+)$/, handler: getWorkout, auth: true },
  { method: "PUT", pattern: /^\/api\/workouts\/(custom-[^/]+)$/, handler: putWorkout, auth: true },
  { method: "DELETE", pattern: /^\/api\/workouts\/(custom-[^/]+)$/, handler: deleteWorkout, auth: true },
  { method: "PUT", pattern: /^\/api\/health\/days$/, handler: putHealthDays, auth: true },
  { method: "DELETE", pattern: /^\/api\/health\/days$/, handler: deleteHealthDays, auth: true },
  { method: "GET", pattern: /^\/api\/changes$/, handler: getChanges, auth: true },
  { method: "PUT", pattern: /^\/api\/fit\/([^/]+)$/, handler: putFit, auth: true },
  { method: "GET", pattern: /^\/api\/fit\/([^/]+)$/, handler: getFit, auth: true },
  { method: "GET", pattern: /^\/api\/routes$/, handler: listRoutes, auth: true },
  { method: "PUT", pattern: /^\/api\/routes\/([^/]+)$/, handler: putRoute, auth: true },
  { method: "GET", pattern: /^\/api\/routes\/([^/]+)$/, handler: getRoute, auth: true },
  { method: "DELETE", pattern: /^\/api\/routes\/([^/]+)$/, handler: deleteRoute, auth: true },
  { method: "GET", pattern: /^\/api\/providers$/, handler: listProviders, auth: true },
  { method: "POST", pattern: /^\/api\/providers\/([a-z]+)\/authorize$/, handler: authorize, auth: true },
  { method: "DELETE", pattern: /^\/api\/providers\/([a-z]+)$/, handler: disconnectProvider, auth: true },
  { method: "GET", pattern: /^\/api\/providers\/([a-z]+)\/activities$/, handler: providerActivities, auth: true },
  { method: "POST", pattern: /^\/api\/providers\/([a-z]+)\/import$/, handler: importProviderRides, auth: true },
  { method: "POST", pattern: /^\/api\/providers\/([a-z]+)\/backfill$/, handler: backfillRides, auth: true },
  { method: "POST", pattern: /^\/api\/push\/tokens$/, handler: registerToken, auth: true },
  { method: "DELETE", pattern: /^\/api\/push\/tokens\/([0-9a-fA-F]+)$/, handler: unregisterToken, auth: true },
  { method: "POST", pattern: /^\/api\/push\/activity$/, handler: pushActivity, auth: true },
  { method: "POST", pattern: /^\/api\/push\/notify$/, handler: pushNotify, auth: true },
  { method: "GET", pattern: /^\/api\/oauth\/([a-z]+)\/callback$/, handler: callback, auth: false, ipLimit: PUBLIC },
  { method: "GET", pattern: /^\/api\/webhooks\/([a-z]+)$/, handler: webhook, auth: false, ipLimit: HOOKS },
  { method: "POST", pattern: /^\/api\/webhooks\/([a-z]+)$/, handler: webhook, auth: false, ipLimit: HOOKS },
];

async function config(ctx: Ctx): Promise<Response> {
  return json({ clerkPublishableKey: ctx.env.CLERK_PUBLISHABLE_KEY ?? "", providers: providerConfig(ctx.env) });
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
