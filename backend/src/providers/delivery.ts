// Workouts on their way out, built here from the plan for every client: the coming week's rides at the rider's FTP, sent
// to the connected destinations, kept on a calendar the rider opted into, sent again after a replan when they changed,
// and written as .zwo files for the Mac's Zwift folder. The settings are the account's, not a device's.
import {
  DeliveryPatch,
  PlanCalendar,
  PlanSend,
  type PlanCalendarEvents,
  type DeliveryState,
  type PlanCalendarAnswer,
  type PlanSendAnswer,
  type ZwoFile,
  type ZwoFiles,
} from "@zephyr/api";
import { calendarEvents, type PlannedSession, plannedWorkout, type WorkoutTemplate, zwoFileName, zwoXML } from "@zephyr/engine";
import type { PlannedWorkout, WorkoutResult } from "../activity";
import type { Ctx } from "../context";
import type { Env } from "../env";
import { HttpError, json, readJson } from "../http";
import { derive, loadRider, type Rider } from "../planning/state";
import { changeStatement } from "../planning/store";
import { type Provider, PROVIDERS, providerById } from "./provider";
import { getTokens, linkFor, validToken } from "./tokens";

/** Today and the six days after it, as Send the next 7 days and the calendar window both cover. */
export const DELIVERY_DAYS = 7;

const isIndoor = (s: PlannedSession) => "ride" in s.kind && s.kind.ride.variant === "indoor";

/** The engine's planned workout in the providers' shape (`cadence: null` when the step has none). */
function forProviders(w: ReturnType<typeof plannedWorkout>): PlannedWorkout {
  return { ...w, steps: w.steps.map((s) => ({ ...s, kind: s.kind as PlannedWorkout["steps"][number]["kind"], cadence: s.cadence ?? null })) };
}

/** Planned rides still to ride from today through the sixth day after, or the sessions named, with their templates. */
function upcomingRides(rider: Rider, opts: { indoorOnly?: boolean; sessionIds?: string[] } = {}): [PlannedSession, WorkoutTemplate][] {
  const { ctx } = rider;
  const first = ctx.cal.day(ctx.now);
  const last = ctx.cal.day(ctx.cal.addDays(ctx.cal.startOfDay(ctx.now), DELIVERY_DAYS - 1));
  const named = opts.sessionIds ? new Set(opts.sessionIds) : null;
  const out: [PlannedSession, WorkoutTemplate][] = [];
  for (const week of rider.state.plan.weeks) {
    for (const s of week.sessions) {
      if (!("ride" in s.kind)) continue;
      if (named ? !named.has(s.id) : s.status !== "planned") continue;
      const day = ctx.cal.day(s.date);
      if (!named && (day < first || day > last)) continue;
      if (opts.indoorOnly && !isIndoor(s)) continue;
      const template = ctx.lib.template(s.kind.ride.templateID);
      if (template) out.push([s, template]);
    }
  }
  return out.sort(([a], [b]) => (a.date < b.date ? -1 : a.date > b.date ? 1 : 0));
}

/**
 * Planned rides with their workouts at the rider's FTP: the sessions named, else every one still planned from today
 * through the sixth day after. Zwift only rides indoors, so it gets only the indoor ones.
 */
export function upcomingWorkouts(rider: Rider, opts: { indoorOnly?: boolean; sessionIds?: string[] } = {}): PlannedWorkout[] {
  const ftp = derive(rider).ftp;
  return upcomingRides(rider, opts).map(([s, t]) => forProviders(plannedWorkout(rider.ctx, s, t, ftp)));
}

/** One workout on its own, today and indoors, as a planned ride under the workout's id. */
function singleWorkout(rider: Rider, workoutId: string): PlannedWorkout {
  const template = rider.ctx.lib.template(workoutId);
  if (!template) throw new HttpError("not_found");
  const session = { id: template.id, date: rider.ctx.cal.startOfDay(rider.ctx.now), kind: { ride: { templateID: template.id, variant: "indoor" } } };
  return forProviders(plannedWorkout(rider.ctx, session as PlannedSession, template, derive(rider).ftp, "indoor"));
}

async function isConnected(env: Env, p: Provider, userId: string): Promise<boolean> {
  const [token, link] = await Promise.all([getTokens(env, p.id, userId), linkFor(env, p.id, userId)]);
  return Boolean(token && link);
}

async function tokenFor(env: Env, p: Provider, userId: string, now: number) {
  try {
    return await validToken(env, p, userId, now);
  } catch (err) {
    console.warn(`${p.id} token refresh`, err);
    return null;
  }
}

/** Destinations that take workouts one by one (Garmin, Zwift); a calendar (intervals.icu) follows its own toggle. */
async function pushDestinations(env: Env, userId: string): Promise<Provider[]> {
  const out: Provider[] = [];
  for (const p of PROVIDERS) {
    if (!p.pushWorkouts || p.capabilities.includes("calendar")) continue;
    if (await isConnected(env, p, userId)) out.push(p);
  }
  return out;
}

// MARK: - The account's settings and each destination's ledger

interface Destination {
  calendarOn: boolean;
  ledger: Record<string, PlannedWorkout>;
  calendarWeek: string | null;
  lastSentAt: number | null;
  lastCalendarAt: number | null;
}

interface Settings {
  autoSend: boolean;
  pastRidesOffered: string[];
}

async function loadSettings(env: Env, userId: string): Promise<Settings> {
  const row = await env.DB.prepare("SELECT auto_send, past_rides_offered FROM delivery_settings WHERE user_id = ?")
    .bind(userId)
    .first<{ auto_send: number; past_rides_offered: string }>();
  // Sending what a replan changed is on until the rider turns it off, as the apps always did.
  return { autoSend: row ? row.auto_send === 1 : true, pastRidesOffered: row ? (JSON.parse(row.past_rides_offered) as string[]) : [] };
}

async function loadDestinations(env: Env, userId: string): Promise<Map<string, Destination>> {
  const { results } = await env.DB.prepare(
    "SELECT provider, calendar_on, ledger, calendar_week, last_sent_at, last_calendar_at FROM delivery_destinations WHERE user_id = ?",
  )
    .bind(userId)
    .all<{ provider: string; calendar_on: number; ledger: string; calendar_week: string | null; last_sent_at: number | null; last_calendar_at: number | null }>();
  return new Map(
    results.map((r) => [
      r.provider,
      { calendarOn: r.calendar_on === 1, ledger: JSON.parse(r.ledger), calendarWeek: r.calendar_week, lastSentAt: r.last_sent_at, lastCalendarAt: r.last_calendar_at },
    ]),
  );
}

const emptyDestination = (): Destination => ({ calendarOn: false, ledger: {}, calendarWeek: null, lastSentAt: null, lastCalendarAt: null });

function saveDestination(env: Env, userId: string, provider: string, d: Destination, now: number): D1PreparedStatement[] {
  return [
    env.DB.prepare(
      `INSERT INTO delivery_destinations (user_id, provider, calendar_on, ledger, calendar_week, last_sent_at, last_calendar_at)
       VALUES (?, ?, ?, ?, ?, ?, ?)
       ON CONFLICT(user_id, provider) DO UPDATE SET calendar_on = excluded.calendar_on, ledger = excluded.ledger,
         calendar_week = excluded.calendar_week, last_sent_at = excluded.last_sent_at, last_calendar_at = excluded.last_calendar_at`,
    ).bind(userId, provider, d.calendarOn ? 1 : 0, JSON.stringify(d.ledger), d.calendarWeek, d.lastSentAt, d.lastCalendarAt),
    changeStatement(env, userId, "delivery", provider, now),
  ];
}

/** The same ride in the same form: what a destination already has needn't go again. */
const sameWorkout = (a: PlannedWorkout, b: PlannedWorkout) => JSON.stringify(a) === JSON.stringify(b);

/** Records what went through; rides no longer coming up are forgotten, so the ledger stays a week long. */
function record(d: Destination, sent: PlannedWorkout[], results: WorkoutResult[], upcoming: PlannedWorkout[], now: number): Destination {
  const ok = new Set(results.filter((r) => r.status === "sent").map((r) => r.id));
  const wanted = new Set(upcoming.map((w) => w.id));
  const ledger: Record<string, PlannedWorkout> = {};
  for (const [id, w] of Object.entries(d.ledger)) if (wanted.has(id)) ledger[id] = w;
  for (const w of sent) if (ok.has(w.id) && wanted.has(w.id)) ledger[w.id] = w;
  return { ...d, ledger, lastSentAt: ok.size > 0 ? now : d.lastSentAt };
}

/** A disconnected provider's toggle and ledger go with it, so reconnecting starts clean. */
export async function forgetDestination(env: Env, userId: string, provider: string, now: number): Promise<void> {
  await env.DB.batch([
    env.DB.prepare("DELETE FROM delivery_destinations WHERE user_id = ? AND provider = ?").bind(userId, provider),
    changeStatement(env, userId, "delivery", provider, now),
  ]);
}

async function deliveryState(env: Env, userId: string): Promise<DeliveryState> {
  const [settings, destinations] = await Promise.all([loadSettings(env, userId), loadDestinations(env, userId)]);
  return {
    ...settings,
    destinations: [...destinations.entries()].map(([provider, d]) => ({
      provider,
      calendar: d.calendarOn,
      lastSentAt: d.lastSentAt,
      lastCalendarAt: d.lastCalendarAt,
    })),
  };
}

/** `GET /api/delivery`. */
export async function getDelivery(ctx: Ctx): Promise<Response> {
  return json(await deliveryState(ctx.env, ctx.userId));
}

/** `PATCH /api/delivery`: auto-send on or off, and the providers already offered past rides. */
export async function patchDelivery(ctx: Ctx): Promise<Response> {
  const body = DeliveryPatch.safeParse(await readJson(ctx.request));
  if (!body.success) throw new HttpError("bad_request");
  const current = await loadSettings(ctx.env, ctx.userId);
  const next = { ...current, ...body.data };
  await ctx.env.DB.batch([
    ctx.env.DB.prepare(
      `INSERT INTO delivery_settings (user_id, auto_send, past_rides_offered, updated_at) VALUES (?, ?, ?, ?)
       ON CONFLICT(user_id) DO UPDATE SET auto_send = excluded.auto_send, past_rides_offered = excluded.past_rides_offered,
         updated_at = excluded.updated_at`,
    ).bind(ctx.userId, next.autoSend ? 1 : 0, JSON.stringify([...new Set(next.pastRidesOffered)].sort()), ctx.now),
    changeStatement(ctx.env, ctx.userId, "delivery", "settings", ctx.now),
  ]);
  return json(await deliveryState(ctx.env, ctx.userId));
}

// MARK: - Sending

async function push(env: Env, p: Provider, userId: string, now: number, workouts: PlannedWorkout[]) {
  const token = await tokenFor(env, p, userId, now);
  try {
    if (!token) throw new Error("no token");
    return { results: await p.pushWorkouts!(env, token, workouts), failed: false };
  } catch (err) {
    console.warn(`${p.id} workout push`, err);
    return { results: [] as WorkoutResult[], failed: true };
  }
}

/** `POST /api/plan/send`: what each destination took; one that failed says so without stopping the others. */
export async function sendPlan(ctx: Ctx): Promise<Response> {
  const body = PlanSend.safeParse(await readJson(ctx.request));
  if (!body.success) throw new HttpError("bad_request");
  const { provider: named, sessionIds, workoutId } = body.data;
  let targets: Provider[];
  if (named) {
    const p = providerById(named);
    if (!p?.pushWorkouts || !(await isConnected(ctx.env, p, ctx.userId))) throw new HttpError("not_found");
    targets = [p];
  } else targets = await pushDestinations(ctx.env, ctx.userId);
  const rider = await loadRider(ctx.env, ctx.userId, ctx.now);
  const single = workoutId ? singleWorkout(rider, workoutId) : null;
  const destinations = await loadDestinations(ctx.env, ctx.userId);
  const deliveries: PlanSendAnswer["deliveries"] = [];
  const writes: D1PreparedStatement[] = [];
  for (const p of targets) {
    const workouts = single ? [single] : upcomingWorkouts(rider, { indoorOnly: p.id === "zwift", sessionIds });
    if (workouts.length === 0) {
      deliveries.push({ provider: p.id, sent: 0, failed: false, results: [] });
      continue;
    }
    const { results, failed } = await push(ctx.env, p, ctx.userId, ctx.now, workouts);
    deliveries.push({ provider: p.id, sent: results.filter((r) => r.status === "sent").length, failed, results });
    if (single || failed) continue;
    // The week as sent, so the next replan sends only what it changes.
    const upcoming = upcomingWorkouts(rider, { indoorOnly: p.id === "zwift" });
    writes.push(...saveDestination(ctx.env, ctx.userId, p.id, record(destinations.get(p.id) ?? emptyDestination(), workouts, results, upcoming, ctx.now), ctx.now));
  }
  if (writes.length) await ctx.env.DB.batch(writes);
  return json({ deliveries } satisfies PlanSendAnswer);
}

function calendarWindow(rider: Rider) {
  const { cal, now } = rider.ctx;
  return { from: cal.day(now), to: cal.day(cal.addDays(cal.startOfDay(now), DELIVERY_DAYS - 1)) };
}

/** `GET /api/plan/calendar`: the events Plan in your calendar writes on the device, notes and times decided here. */
export async function getPlanCalendarEvents(ctx: Ctx): Promise<Response> {
  const rider = await loadRider(ctx.env, ctx.userId, ctx.now);
  const { profile, plan, onboarded } = rider.state;
  const events = onboarded ? calendarEvents(rider.ctx, plan, derive(rider).ftp, profile.equipment, profile.trainingTimes, rider.activities) : [];
  return json({ events } satisfies PlanCalendarEvents);
}

/** `PUT /api/plan/calendar/:provider {on}`: the account's toggle; the coming week on the calendar, or Zephyr's entries off. */
export async function planCalendar(ctx: Ctx): Promise<Response> {
  const p = providerById(ctx.params[0]);
  if (!p?.syncCalendar) throw new HttpError("not_found");
  const body = PlanCalendar.safeParse(await readJson(ctx.request));
  if (!body.success) throw new HttpError("bad_request");
  if (!(await isConnected(ctx.env, p, ctx.userId))) throw new HttpError("not_found");
  const rider = await loadRider(ctx.env, ctx.userId, ctx.now);
  const workouts = body.data.on ? upcomingWorkouts(rider) : [];
  const token = await tokenFor(ctx.env, p, ctx.userId, ctx.now);
  if (!token) throw new HttpError("provider_error");
  try {
    const { results, removed } = await p.syncCalendar(ctx.env, token, calendarWindow(rider), workouts);
    const d = (await loadDestinations(ctx.env, ctx.userId)).get(p.id) ?? emptyDestination();
    const next = { ...d, calendarOn: body.data.on, calendarWeek: body.data.on ? JSON.stringify(workouts) : null, lastCalendarAt: ctx.now };
    await ctx.env.DB.batch(saveDestination(ctx.env, ctx.userId, p.id, next, ctx.now));
    return json({ sent: results.filter((r) => r.status === "sent").length, removed } satisfies PlanCalendarAnswer);
  } catch (err) {
    console.warn(`${p.id} calendar sync`, err);
    throw new HttpError("provider_error");
  }
}

/**
 * After anything that may have changed the plan, from any client or a webhook: each connected destination gets the
 * coming rides it hasn't had in this form (when the rider keeps auto-send on), and each calendar turned on gets the week
 * again when it changed. Runs in the rider's lock, after the write has answered.
 */
export async function deliverChanges(env: Env, userId: string, now: number): Promise<void> {
  const [settings, destinations] = await Promise.all([loadSettings(env, userId), loadDestinations(env, userId)]);
  const pushes = settings.autoSend ? await pushDestinations(env, userId) : [];
  const calendars = PROVIDERS.filter((p) => p.syncCalendar && destinations.get(p.id)?.calendarOn);
  if (pushes.length === 0 && calendars.length === 0) return;
  const rider = await loadRider(env, userId, now);
  if (!rider.state.onboarded) return;
  const writes: D1PreparedStatement[] = [];
  for (const p of pushes) {
    const d = destinations.get(p.id) ?? emptyDestination();
    const upcoming = upcomingWorkouts(rider, { indoorOnly: p.id === "zwift" });
    const changed = upcoming.filter((w) => !d.ledger[w.id] || !sameWorkout(d.ledger[w.id]!, w));
    if (changed.length === 0) continue;
    const { results, failed } = await push(env, p, userId, now, changed);
    if (!failed) writes.push(...saveDestination(env, userId, p.id, record(d, changed, results, upcoming, now), now));
  }
  for (const p of calendars) {
    const d = destinations.get(p.id)!;
    const workouts = upcomingWorkouts(rider);
    const week = JSON.stringify(workouts);
    if (week === d.calendarWeek || !(await isConnected(env, p, userId))) continue;
    const token = await tokenFor(env, p, userId, now);
    if (!token) continue;
    try {
      await p.syncCalendar!(env, token, calendarWindow(rider), workouts);
      writes.push(...saveDestination(env, userId, p.id, { ...d, calendarWeek: week, lastCalendarAt: now }, now));
    } catch (err) {
      console.warn(`${p.id} calendar sync after a replan`, err);
    }
  }
  if (writes.length) await env.DB.batch(writes);
}

// MARK: - Zwift files

/** `GET /api/plan/zwo[?sessionId=]`: the coming week's indoor rides as Zwift files, for the Mac to keep in Zwift's folder. */
export async function planZwo(ctx: Ctx): Promise<Response> {
  const sessionId = ctx.url.searchParams.get("sessionId");
  const rider = await loadRider(ctx.env, ctx.userId, ctx.now);
  const ftp = derive(rider).ftp;
  const rides = sessionId ? upcomingRides(rider, { sessionIds: [sessionId] }) : upcomingRides(rider, { indoorOnly: true });
  if (sessionId && rides.length === 0) throw new HttpError("not_found");
  const files: ZwoFile[] = rides.map(([s, t]) => ({ name: zwoFileName(rider.ctx, s, t), sessionId: s.id, xml: zwoXML(t, ftp) }));
  return json({ files } satisfies ZwoFiles);
}

/** `GET /api/workouts/:id/zwo`: one workout, the library's or the rider's own, as a Zwift file at the rider's FTP. */
export async function workoutZwo(ctx: Ctx): Promise<Response> {
  const rider = await loadRider(ctx.env, ctx.userId, ctx.now);
  const template = rider.ctx.lib.template(decodeURIComponent(ctx.params[0]));
  if (!template) throw new HttpError("not_found");
  // Not "Zephyr-…": the plan's folder sync removes only its own files, and never this one.
  const name = `Custom-${template.name.replace(/[^A-Za-z0-9]+/g, "-")}.zwo`;
  return json({ name, sessionId: null, xml: zwoXML(template, derive(rider).ftp) } satisfies ZwoFile);
}
