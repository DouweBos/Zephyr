// Send workouts and the intervals.icu calendar from the plan the backend holds, built here as the apps build them.
import { calendarEvents, plannedWorkout, zwoFileName, zwoXML } from "@zephyr/engine";
import type { RiderLock } from "../src/riderLock";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { garminWorkoutBody } from "../src/providers/garmin";
import { engineContext } from "../src/planning/state";
import { putTokens, saveLink } from "../src/providers/tokens";
import { toZwo } from "../src/providers/zwift";
import { jsonReply, mockFetch } from "./fetch";
import { makeService, type Service } from "./helpers";

const NOW = new Date("2027-01-08T07:30:00Z");
const ATHLETE = "https://intervals.icu/api/v1/athlete/0";
const GARMIN = "https://apis.garmin.com/workoutportal/workout/v2";

async function onboarded(svc: Service) {
  const token = svc.token();
  const body = { profile: { name: "Sam", focus: "allRound", weeklyHours: 8, ftpOverride: 250, hasSmartTrainer: true }, timeZone: "Europe/Amsterdam" };
  await svc.call("POST", "/api/onboarding", { token, body });
  return token;
}

const lock = (svc: Service) => (svc.env.RIDER_LOCK as unknown as { instances: Map<string, RiderLock> }).instances.get("user_1")!;

async function connect(svc: Service, provider: string) {
  await putTokens(svc.env, provider, "user_1", {
    accessToken: `${provider}-at`, refreshToken: null, expiresAt: Date.UTC(9999, 0, 1), athleteId: `${provider}-1`, athleteName: "Sam Rider",
  });
  await saveLink(svc.env, provider, `${provider}-1`, "user_1", Date.now());
}

/** The plan's rides from today through the sixth day after, each with the workout the engine builds for it at 250 W. */
async function expectedWeek(svc: Service, token: string) {
  const plan = (await svc.call("GET", "/api/plan", { token })).json;
  const ctx = engineContext("Europe/Amsterdam", NOW.getTime());
  return (plan.sessions as { id: string; date: string; session: any }[])
    .filter((s) => s.date >= "2027-01-08" && s.date <= "2027-01-14" && "ride" in s.session.kind && s.session.status === "planned")
    .map((s) => {
      const w = plannedWorkout(ctx, s.session, ctx.lib.template(s.session.kind.ride.templateID)!, 250);
      return { session: s.session, workout: { ...w, steps: w.steps.map((step) => ({ ...step, cadence: step.cadence ?? null })) } };
    });
}

describe("sending workouts from the plan", () => {
  beforeEach(() => {
    vi.useFakeTimers({ toFake: ["Date"] });
    vi.setSystemTime(NOW);
  });
  afterEach(() => {
    vi.useRealTimers();
    vi.unstubAllGlobals();
  });

  it("sends the next 7 days' rides to Garmin and the indoor ones to Zwift, built as the engine builds them", async () => {
    const svc = makeService();
    const token = await onboarded(svc);
    await connect(svc, "garmin");
    await connect(svc, "zwift");
    await connect(svc, "intervals");
    const week = await expectedWeek(svc, token);
    expect(week.length).toBeGreaterThan(0);
    let garminId = 0;
    const { seen } = mockFetch({
      [`POST ${GARMIN}`]: () => jsonReply({ workoutId: ++garminId })(),
      "POST https://apis.garmin.com/training-api/schedule/": jsonReply({ scheduleId: 1 }),
      "POST https://zwift.test/api/link/workouts": jsonReply({ id: "z" }),
    });
    const res = await svc.call("POST", "/api/plan/send", { token, body: {} });
    expect(res.status).toBe(200);
    const garmin = res.json.deliveries.find((d: { provider: string }) => d.provider === "garmin");
    const zwift = res.json.deliveries.find((d: { provider: string }) => d.provider === "zwift");
    // intervals.icu is a calendar: it follows only its own toggle.
    expect(res.json.deliveries.map((d: { provider: string }) => d.provider).sort()).toEqual(["garmin", "zwift"]);
    expect(garmin.sent).toBe(week.length);
    const garminBodies = seen.filter((s) => s.url === GARMIN).map((s) => JSON.parse(s.body));
    expect(garminBodies).toEqual(week.map((w) => garminWorkoutBody(w.workout as never)));
    const indoor = week.filter((w) => w.session.kind.ride.variant === "indoor");
    expect(zwift.sent).toBe(indoor.length);
    const zwiftBodies = seen.filter((s) => s.url.startsWith("https://zwift.test")).map((s) => JSON.parse(s.body));
    expect(zwiftBodies.map((b) => b.workout)).toEqual(indoor.map((w) => toZwo(w.workout as never)));
    expect(seen.some((s) => s.url.startsWith("https://intervals.icu"))).toBe(false);
  });

  it("sends one session to the provider named, and refuses a provider that isn't connected", async () => {
    const svc = makeService();
    const token = await onboarded(svc);
    await connect(svc, "garmin");
    const [first] = await expectedWeek(svc, token);
    const { seen } = mockFetch({
      [`POST ${GARMIN}`]: jsonReply({ workoutId: 9 }),
      "POST https://apis.garmin.com/training-api/schedule/": jsonReply({ scheduleId: 1 }),
    });
    const res = await svc.call("POST", "/api/plan/send", { token, body: { provider: "garmin", sessionIds: [first.session.id] } });
    expect(res.json.deliveries).toEqual([{ provider: "garmin", sent: 1, failed: false, results: [{ id: first.session.id, externalId: "9", status: "sent", message: null }] }]);
    expect(JSON.parse(seen[0].body)).toEqual(garminWorkoutBody(first.workout as never));
    expect((await svc.call("POST", "/api/plan/send", { token, body: { provider: "zwift" } })).status).toBe(404);
    expect((await svc.call("POST", "/api/plan/send", { token, body: { provider: "strava" } })).status).toBe(404);
    expect((await svc.call("POST", "/api/plan/send", { token, body: { sessionIds: [] } })).status).toBe(400);
  });

  it("says a destination failed without stopping the others", async () => {
    const svc = makeService();
    const token = await onboarded(svc);
    await connect(svc, "garmin");
    await connect(svc, "zwift");
    mockFetch({
      [`POST ${GARMIN}`]: () => {
        throw new Error("down");
      },
      "POST https://zwift.test/api/link/workouts": jsonReply({ id: "z" }),
    });
    const res = await svc.call("POST", "/api/plan/send", { token, body: {} });
    const garmin = res.json.deliveries.find((d: { provider: string }) => d.provider === "garmin");
    expect(garmin.sent).toBe(0);
    expect(garmin.results.every((r: { status: string }) => r.status === "failed")).toBe(true);
  });

  it("puts the coming week on the intervals.icu calendar when turned on, and takes Zephyr's entries off when turned off", async () => {
    const svc = makeService();
    const token = await onboarded(svc);
    await connect(svc, "intervals");
    const week = await expectedWeek(svc, token);
    const { seen } = mockFetch({
      [`POST ${ATHLETE}/events/bulk`]: (req) => jsonReply(JSON.parse(req.body).map((e: { external_id: string }, i: number) => ({ id: i, external_id: e.external_id })))(),
      [`GET ${ATHLETE}/events`]: jsonReply([{ id: 1, external_id: "zephyr:old" }, { id: 2, external_id: null }]),
      [`PUT ${ATHLETE}/events/bulk-delete`]: jsonReply({ eventsDeleted: 1 }),
    });
    const on = await svc.call("PUT", "/api/plan/calendar/intervals", { token, body: { on: true } });
    expect(on.json).toEqual({ sent: week.length, removed: 1 });
    const listed = new URL(seen.find((s) => s.method === "GET")!.url);
    expect([listed.searchParams.get("oldest"), listed.searchParams.get("newest")]).toEqual(["2027-01-08", "2027-01-14"]);
    const events = JSON.parse(seen.find((s) => s.url.includes("/events/bulk?"))!.body);
    expect(events.map((e: { external_id: string }) => e.external_id)).toEqual(week.map((w) => `zephyr:${w.session.id}`));
    seen.length = 0;
    const off = await svc.call("PUT", "/api/plan/calendar/intervals", { token, body: { on: false } });
    expect(off.json).toEqual({ sent: 0, removed: 1 });
    expect(seen.map((s) => s.method)).toEqual(["GET", "PUT"]);
    expect((await svc.call("PUT", "/api/plan/calendar/garmin", { token, body: { on: true } })).status).toBe(404);
  });

  it("refuses the calendar for a provider that isn't connected", async () => {
    const svc = makeService();
    const token = await onboarded(svc);
    expect((await svc.call("PUT", "/api/plan/calendar/intervals", { token, body: { on: true } })).status).toBe(404);
  });

  it("keeps the calendar toggle on the account, and puts the week on it again after any client's replan", async () => {
    const svc = makeService();
    const token = await onboarded(svc);
    await connect(svc, "intervals");
    const { seen } = mockFetch({
      [`POST ${ATHLETE}/events/bulk`]: (req) => jsonReply(JSON.parse(req.body).map((e: { external_id: string }, i: number) => ({ id: i, external_id: e.external_id })))(),
      [`GET ${ATHLETE}/events`]: jsonReply([]),
    });
    await svc.call("PUT", "/api/plan/calendar/intervals", { token, body: { on: true } });
    const state = (await svc.call("GET", "/api/delivery", { token })).json;
    expect(state.destinations).toEqual([{ provider: "intervals", calendar: true, lastSentAt: null, lastCalendarAt: NOW.getTime() }]);
    const week = await expectedWeek(svc, token);
    seen.length = 0;
    // A replan that changes nothing on the calendar sends nothing.
    await svc.call("POST", "/api/checkins", { token, body: { date: "2027-01-08", answers: { feeling: 3 } } });
    await lock(svc).idle();
    expect(seen).toHaveLength(0);
    const plan = (await svc.call("GET", "/api/plan", { token })).json;
    const ride = week.find((w) => w.session.date > NOW.toISOString())!;
    await svc.call("POST", "/api/plan/ops", { token, body: { opId: "skip-1", baseRevision: plan.revision, op: { kind: "skip", sessionId: ride.session.id } } });
    await lock(svc).idle();
    const events = JSON.parse(seen.find((s) => s.url.includes("/events/bulk?"))!.body);
    expect(events.map((e: { external_id: string }) => e.external_id)).toEqual(week.filter((w) => w !== ride).map((w) => `zephyr:${w.session.id}`));
  });

  it("after a replan sends each connected destination only the rides it changed, unless auto-send is off", async () => {
    const svc = makeService();
    const token = await onboarded(svc);
    await connect(svc, "garmin");
    let garminId = 0;
    const { seen } = mockFetch({
      [`POST ${GARMIN}`]: () => jsonReply({ workoutId: ++garminId })(),
      "POST https://apis.garmin.com/training-api/schedule/": jsonReply({ scheduleId: 1 }),
    });
    await svc.call("POST", "/api/plan/send", { token, body: {} });
    const sentWeek = seen.filter((s) => s.url === GARMIN).length;
    expect(sentWeek).toBeGreaterThan(0);
    expect((await svc.call("GET", "/api/delivery", { token })).json).toMatchObject({ autoSend: true, destinations: [{ provider: "garmin", lastSentAt: NOW.getTime() }] });
    seen.length = 0;
    const week = await expectedWeek(svc, token);
    const ride = week.find((w) => w.session.date > NOW.toISOString())!;
    let plan = (await svc.call("GET", "/api/plan", { token })).json;
    await svc.call("POST", "/api/plan/ops", { token, body: { opId: "another-1", baseRevision: plan.revision, op: { kind: "anotherLikeThis", sessionId: ride.session.id } } });
    await lock(svc).idle();
    const resent = seen.filter((s) => s.url === GARMIN).map((s) => JSON.parse(s.body));
    expect(resent).toHaveLength(1);
    expect(resent[0]).toEqual(garminWorkoutBody((await expectedWeek(svc, token)).find((w) => w.session.id === ride.session.id)!.workout as never));

    expect((await svc.call("PATCH", "/api/delivery", { token, body: { autoSend: false } })).json.autoSend).toBe(false);
    seen.length = 0;
    plan = (await svc.call("GET", "/api/plan", { token })).json;
    await svc.call("POST", "/api/plan/ops", { token, body: { opId: "another-2", baseRevision: plan.revision, op: { kind: "anotherLikeThis", sessionId: ride.session.id } } });
    await lock(svc).idle();
    expect(seen).toHaveLength(0);
  });

  it("forgets a destination's toggle and what it was sent when it's disconnected", async () => {
    const svc = makeService();
    const token = await onboarded(svc);
    await connect(svc, "intervals");
    mockFetch({
      [`POST ${ATHLETE}/events/bulk`]: jsonReply([]),
      [`GET ${ATHLETE}/events`]: jsonReply([]),
      "DELETE https://intervals.icu": jsonReply({}),
    });
    await svc.call("PUT", "/api/plan/calendar/intervals", { token, body: { on: true } });
    await svc.call("DELETE", "/api/providers/intervals", { token });
    expect((await svc.call("GET", "/api/delivery", { token })).json.destinations).toEqual([]);
  });

  it("sends one workout of the library on its own, for today and indoors", async () => {
    const svc = makeService();
    const token = await onboarded(svc);
    await connect(svc, "garmin");
    const { seen } = mockFetch({
      [`POST ${GARMIN}`]: jsonReply({ workoutId: 5 }),
      "POST https://apis.garmin.com/training-api/schedule/": jsonReply({ scheduleId: 1 }),
    });
    const ctx = engineContext("Europe/Amsterdam", NOW.getTime());
    const template = ctx.lib.templates("threshold")[0]!;
    const res = await svc.call("POST", "/api/plan/send", { token, body: { provider: "garmin", workoutId: template.id } });
    expect(res.json.deliveries[0]).toMatchObject({ provider: "garmin", sent: 1 });
    const session = { id: template.id, date: ctx.cal.startOfDay(ctx.now), kind: { ride: { templateID: template.id, variant: "indoor" } } };
    const w = plannedWorkout(ctx, session as never, template, 250, "indoor");
    expect(JSON.parse(seen[0].body)).toEqual(garminWorkoutBody({ ...w, steps: w.steps.map((s) => ({ ...s, cadence: s.cadence ?? null })) } as never));
    expect((await svc.call("POST", "/api/plan/send", { token, body: { provider: "garmin", workoutId: "no-such-workout" } })).status).toBe(404);
  });

  it("writes the coming week's indoor rides as Zwift files, and one workout as a file, at the rider's FTP", async () => {
    const svc = makeService();
    const token = await onboarded(svc);
    const ctx = engineContext("Europe/Amsterdam", NOW.getTime());
    const week = await expectedWeek(svc, token);
    const indoor = week.filter((w) => w.session.kind.ride.variant === "indoor");
    const { files } = (await svc.call("GET", "/api/plan/zwo", { token })).json;
    expect(files).toEqual(indoor.map((w) => {
      const template = ctx.lib.template(w.session.kind.ride.templateID)!;
      return { name: zwoFileName(ctx, w.session, template), sessionId: w.session.id, xml: zwoXML(template, 250) };
    }));
    const one = (await svc.call("GET", `/api/plan/zwo?sessionId=${week[0].session.id}`, { token })).json.files;
    expect(one.map((f: { sessionId: string }) => f.sessionId)).toEqual([week[0].session.id]);
    const template = ctx.lib.templates("endurance")[0]!;
    const file = (await svc.call("GET", `/api/workouts/${template.id}/zwo`, { token })).json;
    expect(file).toEqual({ name: `Custom-${template.name.replace(/[^A-Za-z0-9]+/g, "-")}.zwo`, sessionId: null, xml: zwoXML(template, 250) });
    expect((await svc.call("GET", "/api/workouts/nothing/zwo", { token })).status).toBe(404);
  });

  it("answers Plan in your calendar's events from the plan, timed at the rider's training times", async () => {
    const svc = makeService();
    const token = await onboarded(svc);
    const ctx = engineContext("Europe/Amsterdam", NOW.getTime());
    await svc.call("PATCH", "/api/profile", { token, body: { fields: { trainingTimes: { value: { "6": 9 * 60 }, updatedAt: 1 } } } });
    const plan = (await svc.call("GET", "/api/plan", { token })).json;
    const { events } = (await svc.call("GET", "/api/plan/calendar", { token })).json;
    const sessions = plan.sessions.map((s: { session: unknown }) => s.session);
    const expected = calendarEvents(ctx, plan.plan, 250, "home", { "6": 540 }, []);
    expect(events).toEqual(expected);
    expect(events.length).toBeGreaterThan(0);
    expect(events.every((e: { sessionId: string }) => sessions.some((s: { id: string }) => s.id === e.sessionId))).toBe(true);
    expect(events.some((e: { start: string | null }) => e.start !== null)).toBe(true);
  });
});
