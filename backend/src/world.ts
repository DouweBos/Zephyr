// Zephyr Ride's server side: the routes everyone rides, the day's events from the engine's calendar, sign-ups, who's
// riding (the lobby) and thumbs-ups. The calendar and lobby are the same for every rider; a signed-in rider's events
// answer adds how each event fits their plan.
import { EventsQuery, KudosRequest } from "@zephyr/api";
import {
  aeolia,
  type CalendarEvent,
  type EngineContext,
  eventDay,
  fieldSeed,
  isRideKind,
  kudosBack,
  lobbyAt,
  publicEventDay,
  TrainingCalendar,
  templateIdOf,
} from "@zephyr/engine";
import world from "../../engine/catalog/world.json";
import type { Ctx } from "./context";
import { HttpError, json, readJson } from "./http";
import { derive, engineContext, loadRider, validZone } from "./planning/state";

/** A fixed body served with a content tag, so a client asking again gets a 304. */
function tagged(body: string): (ctx: Ctx) => Promise<Response> {
  let tag: Promise<string> | undefined;
  return async (ctx) => {
    tag ??= crypto.subtle.digest("SHA-256", new TextEncoder().encode(body)).then((hash) => {
      const hex = Array.from(new Uint8Array(hash).slice(0, 12), (b) => b.toString(16).padStart(2, "0")).join("");
      return `"${hex}"`;
    });
    const etag = await tag;
    const headers = { etag, "cache-control": "public, max-age=300" };
    if (ctx.request.headers.get("if-none-match") === etag) return new Response(null, { status: 304, headers });
    return new Response(body, { headers: { ...headers, "content-type": "application/json" } });
  };
}

/** `GET /api/world/routes`: public, cached by content like the catalog. */
export const getWorldRoutes = tagged(JSON.stringify({ routes: world.routes }));

/** `GET /api/world/climbs`: Summit Isle's gates in order, public, cached by content; a new climb ships as data. */
export const getWorldClimbs = tagged(JSON.stringify({ climbs: world.climbs }));

function query(ctx: Ctx) {
  const parsed = EventsQuery.safeParse({ day: ctx.url.searchParams.get("day") ?? undefined, tz: ctx.url.searchParams.get("tz") ?? undefined });
  if (!parsed.success) throw new HttpError("bad_request", "day is YYYY-MM-DD");
  return parsed.data;
}

/** `GET /api/world/events?day&tz`: the day's events, public. */
export async function getWorldEvents(ctx: Ctx): Promise<Response> {
  const { day, tz } = query(ctx);
  const engine = engineContext(validZone(tz), ctx.now);
  const start = day ? engine.cal.dayStart(day) : engine.cal.startOfDay(engine.now);
  return json({ day: engine.cal.day(start), events: publicEventDay(engine, aeolia, start) });
}

async function signedUp(ctx: Ctx, ids: readonly string[]): Promise<string[]> {
  if (ids.length === 0) return [];
  const { results } = await ctx.env.DB.prepare(
    `SELECT event_id FROM event_signups WHERE user_id = ? AND event_id IN (${ids.map(() => "?").join(",")})`,
  )
    .bind(ctx.userId, ...ids)
    .all<{ event_id: string }>();
  return results.map((r) => r.event_id);
}

/** The rider's engine in `tz` when one is asked for, else in their own zone. */
function inZone(engine: EngineContext, tz: string | undefined): EngineContext {
  return tz ? { ...engine, cal: new TrainingCalendar(validZone(tz)) } : engine;
}

/** The rider's calendar for `day`: their plan's sessions that day and the next, their FTP and weight. */
async function riderDay(ctx: Ctx, day: string | undefined, tz: string | undefined) {
  const rider = await loadRider(ctx.env, ctx.userId, ctx.now);
  const engine = inZone(rider.ctx, tz);
  const cal = engine.cal;
  const start = day ? cal.dayStart(day) : cal.startOfDay(engine.now);
  const all = rider.state.plan.weeks.flatMap((w) => w.sessions);
  const sessions = all.filter((s) => cal.isSameDay(s.date, start) && s.status !== "skipped");
  const tomorrow = all.filter((s) => cal.isSameDay(s.date, cal.addDays(start, 1)));
  const ride = sessions.find((s) => isRideKind(s.kind) && s.status === "planned");
  const template = ride ? engine.lib.template(templateIdOf(ride.kind)) : undefined;
  const planned = ride && template ? { session: ride, template } : undefined;
  const ftp = derive(rider).ftp;
  const kg = rider.state.profile.weightKg;
  return { engine, start, answer: eventDay(engine, aeolia, { day: start, now: engine.now, planned, sessions, tomorrow, ftp, kg }) };
}

/** `GET /api/events?day&tz`: the day's events for the rider, each one's fit to their plan, the offers, category and sign-ups. */
export async function getEvents(ctx: Ctx): Promise<Response> {
  const { day, tz } = query(ctx);
  const { engine, start, answer } = await riderDay(ctx, day, tz);
  const signed = await signedUp(ctx, answer.events.map((e) => e.id));
  return json({ day: engine.cal.day(start), ...answer, signedUp: signed });
}

/** `POST /api/events/:id/signup`: signs the rider up while the event takes riders, answering the event the ride engine runs. */
export async function postEventSignup(ctx: Ctx): Promise<Response> {
  const id = ctx.params[0]!;
  const day = /^(\d{4}-\d{2}-\d{2})-\d{4}$/.exec(id)?.[1];
  if (!day) throw new HttpError("not_found");
  const { answer } = await riderDay(ctx, day, ctx.url.searchParams.get("tz") ?? undefined);
  const event: CalendarEvent | undefined = answer.events.find((e) => e.id === id);
  if (!event) throw new HttpError("not_found");
  if (Date.parse(event.closes) <= ctx.now) throw new HttpError("conflict", "That event has closed.");
  await ctx.env.DB.prepare("INSERT INTO event_signups (user_id, event_id, signed_up_at) VALUES (?, ?, ?) ON CONFLICT DO NOTHING")
    .bind(ctx.userId, id, ctx.now)
    .run();
  // The engine draws a field from the ride's day, so everyone signed up rides with the same riders.
  return json({ event, fieldSeed: fieldSeed(event.start) });
}

/** `GET /api/world/lobby`: who rides on Aeolia now, public and the same for everyone; a client asks once a minute. */
export async function getLobby(ctx: Ctx): Promise<Response> {
  const at = Math.floor(ctx.now / 1000);
  return new Response(JSON.stringify(lobbyAt(at)), {
    headers: { "content-type": "application/json", "cache-control": "public, max-age=30" },
  });
}

/** `POST /api/world/kudos` `{ to }`: a thumbs-up to a rider riding now; now and then one comes back. */
export async function postKudos(ctx: Ctx): Promise<Response> {
  const body = KudosRequest.safeParse(await readJson(ctx.request, 1024));
  if (!body.success) throw new HttpError("bad_request");
  return json({ back: kudosBack(ctx.userId, body.data.to, Math.floor(ctx.now / 1000)) });
}
