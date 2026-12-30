// Workouts on their way out, built here from the plan (the apps build the same with ConnectionsStore): the coming
// week's rides at the rider's FTP, sent to the connected destinations and kept on a calendar the rider opted into.
import { PlanCalendar, PlanSend, type PlanCalendarAnswer, type PlanSendAnswer } from "@zephyr/api";
import { type PlannedSession, plannedWorkout } from "@zephyr/engine";
import type { PlannedWorkout, WorkoutResult } from "../activity";
import type { Ctx } from "../context";
import { HttpError, json, readJson } from "../http";
import { derive, loadRider, type Rider } from "../planning/state";
import { type Provider, PROVIDERS, providerById } from "./provider";
import { getTokens, linkFor, validToken } from "./tokens";

/** Today and the six days after it, as Send the next 7 days and the calendar window both cover. */
export const DELIVERY_DAYS = 7;

const isIndoor = (s: PlannedSession) => "ride" in s.kind && s.kind.ride.variant === "indoor";

/** The engine's planned workout in the providers' shape (`cadence: null` when the step has none). */
function forProviders(w: ReturnType<typeof plannedWorkout>): PlannedWorkout {
  return { ...w, steps: w.steps.map((s) => ({ ...s, kind: s.kind as PlannedWorkout["steps"][number]["kind"], cadence: s.cadence ?? null })) };
}

/**
 * Planned rides with their workouts at the rider's FTP: the sessions named, else every one still planned from today
 * through the sixth day after. Zwift only rides indoors, so it gets only the indoor ones.
 */
export function upcomingWorkouts(rider: Rider, opts: { indoorOnly?: boolean; sessionIds?: string[] } = {}): PlannedWorkout[] {
  const { ctx } = rider;
  const ftp = derive(rider).ftp;
  const first = ctx.cal.day(ctx.now);
  const last = ctx.cal.day(ctx.cal.addDays(ctx.cal.startOfDay(ctx.now), DELIVERY_DAYS - 1));
  const named = opts.sessionIds ? new Set(opts.sessionIds) : null;
  const out: PlannedWorkout[] = [];
  for (const week of rider.state.plan.weeks) {
    for (const s of week.sessions) {
      if (!("ride" in s.kind)) continue;
      if (named ? !named.has(s.id) : s.status !== "planned") continue;
      const day = ctx.cal.day(s.date);
      if (!named && (day < first || day > last)) continue;
      if (opts.indoorOnly && !isIndoor(s)) continue;
      const template = ctx.lib.template(s.kind.ride.templateID);
      if (template) out.push(forProviders(plannedWorkout(ctx, s, template, ftp)));
    }
  }
  return out.sort((a, b) => (a.date < b.date ? -1 : a.date > b.date ? 1 : 0));
}

async function isConnected(ctx: Ctx, p: Provider): Promise<boolean> {
  const [token, link] = await Promise.all([getTokens(ctx.env, p.id, ctx.userId), linkFor(ctx.env, p.id, ctx.userId)]);
  return Boolean(token && link);
}

async function tokenFor(ctx: Ctx, p: Provider) {
  try {
    return await validToken(ctx.env, p, ctx.userId, ctx.now);
  } catch (err) {
    console.warn(`${p.id} token refresh`, err);
    return null;
  }
}

/** Destinations that take workouts one by one (Garmin, Zwift); a calendar (intervals.icu) follows its own toggle. */
async function destinations(ctx: Ctx, named?: string): Promise<Provider[]> {
  if (named) {
    const p = providerById(named);
    if (!p || !p.pushWorkouts) throw new HttpError("not_found");
    if (!(await isConnected(ctx, p))) throw new HttpError("not_found");
    return [p];
  }
  const out: Provider[] = [];
  for (const p of PROVIDERS) {
    if (!p.pushWorkouts || p.capabilities.includes("calendar")) continue;
    if (await isConnected(ctx, p)) out.push(p);
  }
  return out;
}

/** `POST /api/plan/send`: what each destination took; one that failed says so without stopping the others. */
export async function sendPlan(ctx: Ctx): Promise<Response> {
  const body = PlanSend.safeParse(await readJson(ctx.request));
  if (!body.success) throw new HttpError("bad_request");
  const rider = await loadRider(ctx.env, ctx.userId, ctx.now);
  const deliveries: PlanSendAnswer["deliveries"] = [];
  for (const p of await destinations(ctx, body.data.provider)) {
    const workouts = upcomingWorkouts(rider, { indoorOnly: p.id === "zwift", sessionIds: body.data.sessionIds });
    if (workouts.length === 0) {
      deliveries.push({ provider: p.id, sent: 0, failed: false, results: [] });
      continue;
    }
    const token = await tokenFor(ctx, p);
    let results: WorkoutResult[];
    try {
      if (!token) throw new Error("no token");
      results = await p.pushWorkouts!(ctx.env, token, workouts);
    } catch (err) {
      console.warn(`${p.id} workout push`, err);
      deliveries.push({ provider: p.id, sent: 0, failed: true, results: [] });
      continue;
    }
    deliveries.push({ provider: p.id, sent: results.filter((r) => r.status === "sent").length, failed: false, results });
  }
  return json({ deliveries } satisfies PlanSendAnswer);
}

/** `PUT /api/plan/calendar/:provider {on}`: the coming week on the calendar exactly, or Zephyr's entries taken back off. */
export async function planCalendar(ctx: Ctx): Promise<Response> {
  const p = providerById(ctx.params[0]);
  if (!p?.syncCalendar) throw new HttpError("not_found");
  const body = PlanCalendar.safeParse(await readJson(ctx.request));
  if (!body.success) throw new HttpError("bad_request");
  if (!(await isConnected(ctx, p))) throw new HttpError("not_found");
  const rider = await loadRider(ctx.env, ctx.userId, ctx.now);
  const { cal } = rider.ctx;
  const from = cal.day(rider.ctx.now);
  const to = cal.day(cal.addDays(cal.startOfDay(rider.ctx.now), DELIVERY_DAYS - 1));
  const workouts = body.data.on ? upcomingWorkouts(rider) : [];
  const token = await tokenFor(ctx, p);
  if (!token) throw new HttpError("provider_error");
  try {
    const { results, removed } = await p.syncCalendar(ctx.env, token, { from, to }, workouts);
    return json({ sent: results.filter((r) => r.status === "sent").length, removed } satisfies PlanCalendarAnswer);
  } catch (err) {
    console.warn(`${p.id} calendar sync`, err);
    throw new HttpError("provider_error");
  }
}
