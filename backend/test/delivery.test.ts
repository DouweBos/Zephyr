// Send workouts and the intervals.icu calendar from the plan the backend holds, built here as the apps build them.
import { plannedWorkout } from "@zephyr/engine";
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
});
