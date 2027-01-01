import { catalog } from "@zephyr/engine";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { parseOpenMeteo } from "../src/planning/weather";
import { rawDb } from "./d1";
import { jsonReply, mockFetch } from "./fetch";
import { makeService, type Service } from "./helpers";

// A Friday morning in Amsterdam: the weekend's outdoor rides sit inside the weather window.
const NOW = new Date("2027-01-08T07:30:00Z");
const ONBOARDING = { profile: { name: "Sam", focus: "allRound", weeklyHours: 8 }, timeZone: "Europe/Amsterdam", trainingArea: { latitude: 52.37, longitude: 4.9 } };

function openMeteo(rainChance: number) {
  const time: string[] = [];
  const start = Date.UTC(2027, 0, 8);
  for (let h = 0; h < 240; h++) time.push(new Date(start + h * 3_600_000).toISOString().slice(0, 16));
  const fill = (v: number) => time.map(() => v);
  return {
    hourly: {
      time,
      temperature_2m: fill(9),
      precipitation_probability: fill(rainChance),
      precipitation: fill(rainChance > 50 ? 2 : 0),
      wind_speed_10m: fill(12),
      wind_gusts_10m: fill(20),
      weather_code: fill(rainChance > 50 ? 63 : 1),
    },
  };
}

async function onboarded(svc: Service, user = "rider") {
  const token = svc.token(user);
  const res = await svc.call("POST", "/api/onboarding", { token, body: ONBOARDING });
  expect(res.status).toBe(200);
  return { token, plan: res.json.plan };
}

/** Twenty days of hour-long rides before today, as uploads would leave them. */
function seedRides(svc: Service) {
  const db = rawDb(svc.env.DB);
  const power = Array.from({ length: 3600 }, (_, i) => (i % 600 < 300 ? 240 : 180));
  for (let d = 1; d <= 20; d++) {
    const day = new Date(Date.UTC(2027, 0, 8 - d, 8)).toISOString().replace(".000", "");
    const a = { id: `r${d}`, source: "zwift", name: "Ride", sport: "virtualRide", startDate: day, durationSec: 3600, laps: [], streams: { power }, tss: 60, meanMax: { "5": 300, "60": 260, "300": 240, "1200": 230, "3600": 210 } };
    db.prepare("INSERT INTO activities (user_id, id, started_at, source, summary, updated_at) VALUES ('rider', ?, ?, 'zwift', ?, 1)").run(a.id, day, JSON.stringify(a));
  }
}

const op = (opId: string, o: Record<string, unknown>, baseRevision = 1) => ({ opId, baseRevision, op: o });

describe("engine routes", () => {
  beforeEach(() => {
    vi.useFakeTimers({ toFake: ["Date"] });
    vi.setSystemTime(NOW);
  });
  afterEach(() => {
    vi.useRealTimers();
    vi.unstubAllGlobals();
  });

  it("serves a sample cycle per focus to anyone", async () => {
    const res = await makeService().call("GET", "/api/sample-plans?hours=6");
    expect(res.status).toBe(200);
    expect(res.json.plans.map((p: { focus: string }) => p.focus)).toEqual(["gettingStarted", "comeback", "allRound", "climbing", "sprint", "endurance"]);
    expect(res.json.plans[0].plan.weeks.length).toBeGreaterThan(0);
    expect((await makeService().call("GET", "/api/sample-plans?hours=99")).status).toBe(400);
  });

  it("builds the first plan at onboarding as revision 1, recording the engine version", async () => {
    const svc = makeService();
    const { token, plan } = await onboarded(svc);
    expect(plan.revision).toBe(1);
    expect(plan.engineVersion).toMatch(/^\d+\.\d+\.\d+$/);
    expect(plan.sessions.length).toBeGreaterThan(5);
    const profile = await svc.call("GET", "/api/profile", { token });
    expect(profile.json.fields.onboarded.value).toBe(true);
    expect(profile.json.fields.focus.value).toBe("allRound");
    expect(profile.json.fields.timeZone.value).toBe("Europe/Amsterdam");
    const read = await svc.call("GET", "/api/plan?from=2027-01-04&to=2027-01-10", { token });
    expect(read.json.revision).toBe(1);
    expect(read.json.sessions.every((s: { date: string }) => s.date >= "2027-01-04" && s.date <= "2027-01-10")).toBe(true);
    expect(read.json.weeks).toEqual([expect.objectContaining({ start: "2027-01-04", phase: expect.any(String), weekInCycle: expect.any(Number) })]);
    expect(plan.weeks.length).toBeGreaterThanOrEqual(4);
  });

  it("refuses plan ops before onboarding with the reason, and remembers the answer", async () => {
    const svc = makeService();
    const token = svc.token();
    const res = await svc.call("POST", "/api/plan/ops", { token, body: op("a", { kind: "skip", sessionId: "s1" }, 0) });
    expect(res.json).toEqual({ applied: false, reason: "Finish onboarding first: there's no plan to change yet." });
  });

  it("skips a session into a new revision and answers what changed", async () => {
    const svc = makeService();
    mockFetch({ "GET https://api.open-meteo.com/": jsonReply(openMeteo(10)) });
    const { token, plan } = await onboarded(svc);
    const target = plan.sessions.find((s: { date: string; session: { status: string } }) => s.date >= "2027-01-08" && s.session.status === "planned");
    const res = await svc.call("POST", "/api/plan/ops", { token, body: op("skip-1", { kind: "skip", sessionId: target.id }) });
    expect(res.json.applied).toBe(true);
    expect(res.json.changed).toEqual([target.id]);
    expect(res.json.plan.revision).toBe(2);
    expect(res.json.plan.sessions.find((s: { id: string }) => s.id === target.id).session.status).toBe("skipped");
    const again = await svc.call("POST", "/api/plan/ops", { token, body: op("skip-1", { kind: "skip", sessionId: target.id }) });
    expect(again.json).toEqual(res.json);
    const twice = await svc.call("POST", "/api/plan/ops", { token, body: op("skip-2", { kind: "skip", sessionId: target.id }, 2) });
    expect(twice.json.applied).toBe(false);
    expect(twice.json.reason).toMatch(/isn't planned any more/);
  });

  it("a logged strength session sets the next targets and lists in the recent sessions", async () => {
    const svc = makeService();
    mockFetch({ "GET https://api.open-meteo.com/": jsonReply(openMeteo(10)) });
    const { token } = await onboarded(svc);
    const before = await svc.call("GET", "/api/strength", { token });
    expect(before.status).toBe(200);
    expect(before.json.next["str-foundation-a"].squat).toEqual({ reps: 6, reason: "start" });
    const set = (i: number) => ({ id: `s${i}`, reps: 8, weightKg: 60, completed: true });
    const log = {
      templateID: "str-foundation-a",
      performedAt: "2027-01-07T17:00:00.000Z",
      durationMinutes: 45,
      exercises: [
        { exerciseID: "squat", sets: [0, 1, 2, 3].map(set) },
        { exerciseID: "bench-press", skipped: true, sets: [] },
        { exerciseID: "pulldown", replaces: "row", sets: [{ id: "r", reps: 8, weightKg: 40, completed: true }] },
        { exerciseID: "plank", isTimed: true, sets: [{ id: "p", reps: 45, weightKg: 0, completed: true }] },
      ],
      notes: "",
      sessionRPE: 7,
      equipment: "home",
    };
    expect((await svc.call("PUT", "/api/strength/log-1", { token, body: { log } })).status).toBe(200);
    const after = await svc.call("GET", "/api/strength", { token });
    expect(after.json.equipment).toBe("home");
    expect(after.json.next["str-foundation-a"].squat).toEqual({ reps: 6, weightKg: 62.5, reason: "addWeight" });
    expect(after.json.last.pulldown.sets).toEqual([{ reps: 8, weightKg: 40 }]);
    expect(after.json.last["bench-press"]).toBeUndefined();
    expect(after.json.recent[0]).toMatchObject({ activityId: "strength-log-1", completedSets: 6 });
    expect(after.json.last28Days).toBe(1);
  });

  it("opted out of strength through the settings op, nothing plans or offers strength; opting back in plans it", async () => {
    const svc = makeService();
    mockFetch({ "GET https://api.open-meteo.com/": jsonReply(openMeteo(90)) });
    const { token } = await onboarded(svc);
    type Row = { id: string; date: string; session: { kind: { strength?: unknown }; status: string } };
    const strengthFrom = (rows: Row[]) => rows.filter((s) => s.date >= "2027-01-08" && s.session.kind.strength !== undefined);
    expect((await svc.call("POST", "/api/plan/ops", { token, body: op("bad", { kind: "settings", fields: { strengthPerWeek: 3 } }) })).status).toBe(400);
    const off = await svc.call("POST", "/api/plan/ops", { token, body: op("off", { kind: "settings", fields: { strengthPerWeek: 0 } }) });
    expect(off.json.applied).toBe(true);
    expect(strengthFrom(off.json.plan.sessions)).toEqual([]);
    expect(Object.values(off.json.plan.actions).every((a) => (a as { strength: unknown }).strength === null)).toBe(true);
    const today = await svc.call("GET", "/api/today", { token });
    expect(today.json.unplanned.strengthTemplateId).toBeNull();
    const offered = today.json.weather.flatMap((w: { options: { id: string }[] }) => w.options.map((o) => o.id));
    expect(offered.length).toBeGreaterThan(0);
    expect(offered.some((id: string) => id.startsWith("strength-"))).toBe(false);
    const ride = off.json.plan.sessions.find((s: Row) => s.date >= "2027-01-08" && s.session.status === "planned" && s.session.kind.strength === undefined);
    const swap = await svc.call("POST", "/api/plan/ops", { token, body: op("swap", { kind: "swap", sessionId: ride.id, option: "strength-str-maintenance" }, 2) });
    expect(swap.json).toEqual({ applied: false, reason: "That swap isn't on offer any more." });
    const on = await svc.call("POST", "/api/plan/ops", { token, body: op("on", { kind: "settings", fields: { strengthPerWeek: 2 } }, 2) });
    expect(on.json.plan.sessions.some((s: Row) => s.date > "2027-01-10" && s.session.kind.strength !== undefined)).toBe(true);
  });

  it("refuses a move into a day that has gone, keeping the plan", async () => {
    const svc = makeService();
    const { token, plan } = await onboarded(svc);
    const target = plan.sessions.find((s: { date: string; session: { status: string } }) => s.date > "2027-01-08" && s.session.status === "planned");
    const res = await svc.call("POST", "/api/plan/ops", { token, body: op("m", { kind: "move", sessionId: target.id, to: "2027-01-05" }) });
    expect(res.json).toEqual({ applied: false, reason: "That day has gone." });
    expect((await svc.call("GET", "/api/plan", { token })).json.revision).toBe(1);
  });

  it("offers weather swaps for a wet weekend from Open-Meteo, and applies the indoor one", async () => {
    const svc = makeService();
    const { seen } = mockFetch({ "GET https://api.open-meteo.com/": jsonReply(openMeteo(90)) });
    const { token } = await onboarded(svc);
    const today = await svc.call("GET", "/api/today", { token });
    expect(today.status).toBe(200);
    expect(seen[0].url).toContain("latitude=52.4&longitude=4.9");
    expect(today.json.weather.length).toBeGreaterThan(0);
    const flagged = today.json.weather[0];
    expect(flagged.reason).toMatch(/rain/i);
    expect(flagged.options[0].id).toBe("indoor");
    // The outlook carries every outdoor ride the forecast reaches, so a session's detail shows its weather; and the hours.
    expect(today.json.outlook.map((o: { sessionId: string }) => o.sessionId)).toContain(flagged.sessionId);
    expect(today.json.forecast.length).toBeGreaterThan(24);
    expect(today.json.forecast[0].date <= "2027-01-08T07:30:00Z").toBe(true);
    const res = await svc.call("POST", "/api/plan/ops", { token, body: op("w", { kind: "swap", sessionId: flagged.sessionId, option: "indoor" }) });
    expect(res.json.applied).toBe(true);
    const swapped = res.json.plan.sessions.find((s: { id: string }) => s.id === flagged.sessionId).session;
    expect(swapped.kind.ride.variant).toBe("indoor");
    expect(swapped.swap.kind).toBeDefined();
    // The forecast is cached per area, so the op didn't fetch it again.
    expect(seen.length).toBe(1);
    const undo = await svc.call("POST", "/api/plan/ops", { token, body: op("u", { kind: "undoSwap", sessionId: flagged.sessionId }, 2) });
    expect(undo.json.plan.sessions.find((s: { id: string }) => s.id === flagged.sessionId).session.kind.ride.variant).toBe("outdoor");
  });

  it("answers Today without weather when Open-Meteo fails", async () => {
    const svc = makeService();
    mockFetch({ "GET https://api.open-meteo.com/": () => new Response("down", { status: 503 }) });
    const { token } = await onboarded(svc);
    const today = await svc.call("GET", "/api/today", { token });
    expect(today.json.date).toBe("2027-01-08");
    expect(today.json.weather).toEqual([]);
    expect(today.json.outlook).toEqual([]);
    expect(today.json.forecast).toEqual([]);
    expect(today.json.week.phase).toBeDefined();
    expect(today.json.level.number).toBe(1);
  });

  it("starts and ends a break, shapes training with what the rules held back, and shuffles a workout", async () => {
    const svc = makeService();
    const { token, plan } = await onboarded(svc);
    const brk = await svc.call("POST", "/api/plan/ops", { token, body: op("b", { kind: "break", reason: "sick" }) });
    expect(brk.json.applied).toBe(true);
    const profile = await svc.call("GET", "/api/profile", { token });
    expect(profile.json.fields.breaks.value[0].reason).toBe("sick");
    const end = await svc.call("POST", "/api/plan/ops", { token, body: op("e", { kind: "endBreak" }, 2) });
    expect(end.json.applied).toBe(true);
    expect(end.json.notice).toBe("Welcome back. Your plan picks up as it was.");
    const shape = await svc.call("POST", "/api/plan/ops", { token, body: op("s", { kind: "shape", bias: { nudges: { endurance: { amount: 1, intensity: 0 } } } }, 3) });
    expect(shape.json.applied).toBe(true);
    expect(shape.json.days).toBeInstanceOf(Array);
    expect(shape.json.warnings).toEqual([]);
    const harder = await svc.call("POST", "/api/plan/ops", { token, body: op("h", { kind: "shape", bias: { nudges: { vo2max: { amount: 2, intensity: 0 } } } }, 4) });
    expect(harder.json.heldBack).toContain("More VO2max, not much more, until your fitness is higher: newer riders do as well on a more mixed week.");
    expect(harder.json.days[0]).toMatchObject({ before: expect.any(Array), after: expect.any(Array) });
    // "For this block": the backend ends the nudges with the block, from the plan's anchor.
    const block = await svc.call("POST", "/api/plan/ops", { token, body: op("k", { kind: "shape", bias: { nudges: { threshold: { amount: 1, intensity: 0 } } }, forThisBlock: true }, 5) });
    expect(block.json.applied).toBe(true);
    const bias = (await svc.call("GET", "/api/profile", { token })).json.fields.trainingBias.value;
    expect(bias.nudges.threshold.until).toBe("2027-01-31T23:00:00Z");
    const ride = plan.sessions.find((s: { date: string; session: { kind: { ride?: unknown }; status: string } }) => s.date > "2027-01-08" && s.session.kind.ride && s.session.status === "planned");
    const shuffle = await svc.call("POST", "/api/plan/ops", { token, body: op("x", { kind: "anotherLikeThis", sessionId: ride.id }, 3) });
    expect(typeof shuffle.json.applied).toBe("boolean");
  }, 20_000);

  it("answers what the planner allows on each session, and holds ops to it", async () => {
    const svc = makeService();
    const token = svc.token("rider");
    const plan = (await svc.call("POST", "/api/onboarding", { token, body: { ...ONBOARDING, profile: { ...ONBOARDING.profile, hasSmartTrainer: false } } })).json.plan;
    expect(Object.keys(plan.actions).length).toBeGreaterThan(0);
    const outdoor = plan.sessions.find((s: { date: string; session: { kind: { ride?: { variant: string } }; status: string } }) =>
      s.date >= "2027-01-08" && s.session.kind.ride?.variant === "outdoor" && s.session.status === "planned");
    // Onboarding didn't say there's a smart trainer: riding indoors is refused, with the reason the plan already gave.
    expect(plan.actions[outdoor.id].rideIndoors).toEqual({ allowed: false, reason: "Riding indoors needs a smart trainer: add yours in Settings." });
    const indoors = await svc.call("POST", "/api/plan/ops", { token, body: op("i", { kind: "swap", sessionId: outdoor.id, option: "indoor" }) });
    expect(indoors.json).toEqual({ applied: false, reason: "Riding indoors needs a smart trainer: add yours in Settings." });
    for (const target of plan.actions[outdoor.id].moveTo) expect(target.day >= "2027-01-08").toBe(true);
    // A ride's strength swap is on offer whatever the weather.
    const strength = plan.actions[outdoor.id].strength;
    const swapped = await svc.call("POST", "/api/plan/ops", { token, body: op("s", { kind: "swap", sessionId: outdoor.id, option: strength.option }) });
    expect(swapped.json.applied).toBe(true);
    expect(swapped.json.plan.sessions.find((s: { id: string }) => s.id === outdoor.id).session.kind.strength.templateID).toBe(strength.templateID);
    expect(swapped.json.plan.actions[outdoor.id]).toBeDefined();
  }, 20_000);

  it("swaps in the rider's own workout, and refuses one it doesn't know", async () => {
    const svc = makeService();
    const { token, plan } = await onboarded(svc);
    const put = await svc.call("PUT", "/api/workouts/custom-1", { token, body: { name: "Over-unders", notation: "wu10 3x(2@95, 1@105) cd10" } });
    expect(put.status).toBe(200);
    const ride = plan.sessions.find((s: { date: string; session: { kind: { ride?: unknown }; status: string } }) => s.date > "2027-01-08" && s.session.kind.ride && s.session.status === "planned");
    const res = await svc.call("POST", "/api/plan/ops", { token, body: op("c", { kind: "swapWorkout", sessionId: ride.id, workoutId: "custom-1" }) });
    expect(res.json.applied).toBe(true);
    expect(res.json.plan.sessions.find((s: { id: string }) => s.id === ride.id).session.kind.ride.templateID).toBe("custom-1");
    const unknown = await svc.call("POST", "/api/plan/ops", { token, body: op("d", { kind: "swapWorkout", sessionId: ride.id, workoutId: "custom-nope" }, 2) });
    expect(unknown.json).toEqual({ applied: false, reason: "There's no workout with that id in the library or your workouts." });
  });

  it("rescores the sessions a saved workout is swapped into, and puts them back when it's deleted", async () => {
    const svc = makeService();
    const { token, plan } = await onboarded(svc);
    await svc.call("PUT", "/api/workouts/custom-1", { token, body: { name: "Short", notation: "wu10 3x(2@95, 1@105) cd10" } });
    const ride = plan.sessions.find((s: { date: string; session: { kind: { ride?: unknown }; status: string } }) => s.date > "2027-01-08" && s.session.kind.ride && s.session.status === "planned");
    await svc.call("POST", "/api/plan/ops", { token, body: op("c", { kind: "swapWorkout", sessionId: ride.id, workoutId: "custom-1" }) });
    const session = async () => (await svc.call("GET", "/api/plan", { token })).json.sessions.find((s: { id: string }) => s.id === ride.id).session;
    const short = await session();
    await svc.call("PUT", "/api/workouts/custom-1", { token, body: { name: "Long", notation: "wu10 6x(8@95, 4@105) cd10" } });
    const long = await session();
    expect(long.kind.ride.templateID).toBe("custom-1");
    expect(long.durationMinutes).toBeGreaterThan(short.durationMinutes);
    expect(long.plannedTSS).toBeGreaterThan(short.plannedTSS);
    await svc.call("DELETE", "/api/workouts/custom-1", { token });
    const back = await session();
    expect(back.kind).toEqual(ride.session.kind);
    expect(back.swap).toBeUndefined();
  });

  it("logs a strength session as a scored activity and replans", async () => {
    const svc = makeService();
    const { token } = await onboarded(svc);
    const template = catalog.strengthSessions[0];
    const log = {
      templateID: template.id,
      performedAt: "2027-01-08T06:30:00Z",
      durationMinutes: 40,
      exercises: [{ exerciseID: template.exercises[0].exerciseID, sets: [{ id: "a", reps: 8, weightKg: 40, completed: true }] }],
      notes: "",
      sessionRPE: 7,
    };
    const res = await svc.call("PUT", "/api/strength/log-1", { token, body: { log } });
    expect(res.status).toBe(200);
    expect(res.json.activity.id).toBe("strength-log-1");
    expect(res.json.activity.tss).toBeGreaterThan(0);
    const listed = await svc.call("GET", "/api/activities", { token });
    expect(listed.json.activities.map((a: { id: string }) => a.id)).toEqual(["strength-log-1"]);
    expect((await svc.call("PUT", "/api/strength/log-2", { token, body: { log: { ...log, templateID: "nope" } } })).status).toBe(400);
  });

  it("takes the morning check-in, and readiness reads it once there's history", async () => {
    const svc = makeService();
    const { token } = await onboarded(svc);
    seedRides(svc);
    const res = await svc.call("POST", "/api/checkins", { token, body: { date: "2027-01-08", answers: { feeling: 2, soreness: 3 } } });
    expect(res.json.changed).toEqual([]);
    const today = await svc.call("GET", "/api/today", { token });
    expect(today.json.readiness.feeling).toBe(2);
    expect(today.json.readiness.soreness).toBe(3);
    expect(today.json.readiness.factors.map((f: { title: string }) => f.title)).toEqual(expect.arrayContaining(["Feeling", "Soreness"]));
    expect((await svc.call("POST", "/api/checkins", { token, body: { date: "2027-01-08", answers: { feeling: 9 } } })).status).toBe(400);
  });

  it("answers progress and achievements from the rider's rides", async () => {
    const svc = makeService();
    const { token } = await onboarded(svc);
    seedRides(svc);
    const progress = await svc.call("GET", "/api/progress?range=4w", { token });
    expect(progress.status).toBe(200);
    expect(progress.json.fitness.length).toBeGreaterThan(20);
    expect(progress.json.totals).toMatchObject({ activities: 20, seconds: 72_000, tss: 1200 });
    expect(progress.json.powerCurve["60"]).toBe(260);
    expect(progress.json.weeklyLoad.length).toBeGreaterThan(2);
    expect((await svc.call("GET", "/api/progress?range=2d", { token })).status).toBe(400);
    const achievements = await svc.call("GET", "/api/achievements", { token });
    expect(achievements.json.awards.length).toBe(20);
    expect(achievements.json.level.number).toBeGreaterThanOrEqual(1);
    // The Garage's locks and the ride snapshot come with it, so no device holds the rules.
    expect(achievements.json.garage.total).toBe(achievements.json.garage.unlocked + achievements.json.garage.locked.length);
    expect(achievements.json.ride.xp).toBe(achievements.json.level.xp);
    expect(achievements.json.ride.levels[0].number).toBe(achievements.json.level.number + 1);
    expect(achievements.json.ride.minutesLeftToday).toBeLessThanOrEqual(300);
  });

  it("keeps custom workouts: save, read, list, preview and delete", async () => {
    const svc = makeService();
    const token = svc.token();
    expect((await svc.call("PUT", "/api/workouts/custom-x", { token, body: { name: "Bad", notation: "nonsense" } })).status).toBe(400);
    await svc.call("PUT", "/api/workouts/custom-x", { token, body: { name: "Sweet spot", notation: "wu10 2x(15@90, 5@55)" } });
    expect((await svc.call("GET", "/api/workouts/custom-x", { token })).json.name).toBe("Sweet spot");
    const listed = (await svc.call("GET", "/api/workouts", { token })).json.workouts;
    expect(listed).toHaveLength(1);
    expect(listed[0].template.indoor.durationSec).toBe(3000);
    expect(listed[0].template.category).toBe("sweetSpot");
    const preview = await svc.call("POST", "/api/workouts/preview", { token, body: { notation: "wu10 2x(15@90, 5@55)" } });
    expect(preview.json.durationSec).toBe(3000);
    expect(preview.json.tss).toBeGreaterThan(40);
    expect(preview.json.blocks.map((b: { kind: string }) => b.kind)).toEqual(["warmup", "intervals"]);
    // The builder sends its blocks; the backend writes the notation it saves.
    const fromBlocks = await svc.call("POST", "/api/workouts/preview", { token, body: { blocks: preview.json.blocks } });
    expect(fromBlocks.json.notation).toBe("wu10@45-70 2x(15@90, 5@55)");
    expect(fromBlocks.json.workout.indoor).toEqual(preview.json.workout.indoor);
    expect((await svc.call("POST", "/api/workouts/preview", { token, body: {} })).status).toBe(400);
    await svc.call("DELETE", "/api/workouts/custom-x", { token });
    expect((await svc.call("GET", "/api/workouts/custom-x", { token })).status).toBe(404);
    expect((await svc.call("PUT", "/api/workouts/plain", { token, body: { name: "x", notation: "10@55" } })).status).toBe(404);
  });

  it("imports a .zwo file into a draft, and refuses what isn't a workout with the reason", async () => {
    const svc = makeService();
    const token = svc.token();
    const zwo = `<workout_file><name>Tempo</name><sportType>bike</sportType><workout><SteadyState Duration="600" Power="0.55"/><SteadyState Duration="1200" Power="0.8"/></workout></workout_file>`;
    const res = await svc.call("POST", "/api/workouts/import?fileName=tempo.zwo", { token, raw: zwo });
    expect(res.status).toBe(200);
    expect(res.json.format).toBe("zwo");
    expect(res.json.workout.name).toBe("Tempo");
    expect(res.json.workout.id).toMatch(/^custom-/);
    expect(res.json.preview.durationSec).toBe(1800);
    const bad = await svc.call("POST", "/api/workouts/import?fileName=notes.txt", { token, raw: "hello" });
    expect(bad.status).toBe(400);
    expect(bad.json.reason).toBeTruthy();
  });

  it("reads Open-Meteo's hours as the engine's forecast", () => {
    const [first] = parseOpenMeteo(openMeteo(80));
    expect(first).toEqual({
      date: "2027-01-08T00:00:00Z",
      temperatureC: 9,
      precipitationChance: 0.8,
      precipitationMM: 2,
      windSpeedKph: 12,
      windGustKph: 20,
      symbol: "cloud.rain",
      condition: "Rain",
    });
  });

  it("answers each Health marker against the baseline it computes from the iPhone's daily summaries", async () => {
    const svc = makeService();
    const { token } = await onboarded(svc);
    expect((await svc.call("GET", "/api/today", { token })).json.health).toBeNull();
    const days = Array.from({ length: 30 }, (_, i) => ({
      date: new Date(Date.UTC(2027, 0, 8 - i)).toISOString().slice(0, 10),
      hrvMs: i < 4 ? 40 : 62 + (i % 3),
      restingHr: 48 + (i % 2),
      sleepS: 27_000,
    }));
    await svc.call("PUT", "/api/health/days", { token, body: { days } });
    const { health } = (await svc.call("GET", "/api/today", { token })).json;
    expect(health.hrv.state).toBe("ready");
    expect(health.hrv.marker.status).toBe("low");
    expect(health.hrv.marker.normalLow).toBeGreaterThan(40);
    expect(health.restingHeartRate.state).toBe("ready");
    expect(health.sleep.state).toBe("ready");
    await svc.call("DELETE", "/api/health/days", { token });
    expect((await svc.call("GET", "/api/today", { token })).json.health).toBeNull();
  }, 20_000);
});
