import { beforeEach, describe, expect, it } from "vitest";
import type { HostEvent, HostStatus, HudNumbers, RideDriver, RideSummary } from "../src/app/ride/driver";
import { activityFrom, rideSetup, useRide, type RideContext } from "../src/app/ride/store";
import { usePlan } from "../src/app/stores/plan";
import { useCatalog } from "../src/app/stores/catalog";
import { mockApi } from "./fetch";
import { useFixtureCatalog } from "./fixtures";

const SUMMARY: RideSummary = {
  activity: {
    name: "VO2max 5×4",
    start: 1_800_000_000,
    durationSec: 120,
    distanceM: 1100,
    elevationM: 3,
    avgPower: 210,
    normalizedPower: 220,
    laps: [{ startSec: 0, durationSec: 120 }],
    tss: 4,
    meanMax: [{ seconds: 1, watts: 400 }, { seconds: 60, watts: 230 }],
    streams: { time: [0, 1], power: [200, 210] },
    powerSource: { kind: "trainer", name: "Mock KICKR" },
    avgHeartRate: null,
  },
  sessionTSS: 3.5,
  sessionID: "s1",
  workoutID: "vo2-5x4",
  compliance: { score: 0.9 },
  segmentEfforts: [],
};

/** A stand-in for the engine: a ride that starts on power once the world is in, and counts time when told. */
function fakeDriver() {
  const s = {
    progress: 0,
    worldReady: false,
    phase: 0,
    paused: false,
    seconds: 0,
    distance: 0,
    manual: null as number | null,
    devices: 0,
    status: {} as HostStatus,
    events: [] as HostEvent[],
    commands: [] as Record<string, unknown>[],
    loaded: 0,
    cleared: 0,
  };
  const driver: RideDriver = {
    backend: "WebGPU",
    progress: () => s.progress,
    worldError: () => null,
    worldLoaded: () => {
      s.worldReady = true;
      s.loaded++;
    },
    numbers: (): HudNumbers => ({
      power: s.manual ?? 0, cadence: 85, heartRate: NaN, speed: 30, distance: s.distance, routeM: s.distance, routeLength: 19380,
      elevation: 5, grade: 0.01, climbed: 0, seconds: s.seconds, phase: s.phase, paused: s.paused ? 1 : 0,
      worldReady: s.worldReady ? 1 : 0, devices: s.devices, manual: s.manual !== null ? 1 : 0,
    }),
    status: () => s.status,
    events: () => s.events.splice(0),
    command: (c) => {
      s.commands.push(c);
      if (c.do === "pause") s.paused = !s.paused;
      if (c.do === "finish") {
        s.phase = 2;
        s.events.push({ type: "finished", summary: s.seconds >= 60 ? SUMMARY : null });
      }
    },
    setManual: (w) => {
      s.manual = w;
    },
    clearManual: () => {
      s.manual = null;
      s.cleared++;
    },
    setCamera: () => {},
    profile: () => [5, 6, 7],
    fit: () => new Uint8Array([14, 16, 0, 0, 0, 0, 0, 0, 46, 70, 73, 84]),
    bluetooth: {
      available: true,
      connected: (role) => (s.devices & (1 << role)) !== 0,
      name: () => "Mock KICKR",
      connect: async (role) => {
        s.devices |= 1 << role;
      },
      disconnect: (role) => {
        s.devices &= ~(1 << role);
      },
    },
    onTick: () => {},
    close: () => {},
  };
  /** Rides `seconds` on: starts once the world is in and there's power, counts while riding and not paused. */
  const ride = (seconds: number) => {
    for (let k = 0; k < seconds; k++) {
      if (s.phase === 0 && s.worldReady && ((s.manual ?? 0) > 0 || s.devices & 1)) s.phase = 1;
      if (s.phase === 1 && !s.paused) {
        s.seconds++;
        s.distance += 9;
      }
      useRide.getState().tick();
    }
  };
  return { s, driver, ride };
}

function context(workout = true): RideContext {
  const template = useCatalog.getState().library!.template("vo2-5x4")!;
  return {
    routeId: "polder-loop",
    routeName: "Polder Loop",
    ftp: 250,
    kg: 72,
    thresholdHR: 170,
    workout: workout ? { template } : undefined,
    sessionId: workout ? "s1" : undefined,
  };
}

async function open(workout = true) {
  const fake = fakeDriver();
  await useRide.getState().open(context(workout), async () => fake.driver);
  return fake;
}

beforeEach(() => {
  useFixtureCatalog();
  useRide.getState().close();
  usePlan.setState({ plan: null, error: null, busy: null, loading: false, lastChanges: [] });
});

describe("Zephyr Ride's ride", () => {
  it("waits for the world, then rides on manual power until a trainer connects", async () => {
    const { s, ride } = await open();
    s.progress = 0.4;
    ride(5);
    expect(useRide.getState().phase).toBe("waiting");
    expect(s.loaded).toBe(0);
    expect(s.seconds).toBe(0);
    s.progress = 1;
    ride(5);
    expect(s.loaded).toBe(1);
    expect(useRide.getState().phase).toBe("riding");
    // 60% of the 250 W FTP to start.
    expect(s.manual).toBe(150);
    expect(useRide.getState().manual).toBe(true);
    await useRide.getState().connect(0);
    expect(useRide.getState().manual).toBe(false);
    expect(s.cleared).toBe(1);
    expect(s.manual).toBeNull();
  });

  it("pauses and resumes through the engine", async () => {
    const { s, ride } = await open();
    s.progress = 1;
    ride(10);
    useRide.getState().togglePause();
    expect(s.commands).toEqual([{ do: "pause" }]);
    expect(useRide.getState().phase).toBe("paused");
    const at = s.seconds;
    ride(5);
    expect(s.seconds).toBe(at);
    useRide.getState().togglePause();
    expect(useRide.getState().phase).toBe("riding");
  });

  it("ends at once under a minute with nothing to save, and asks first after", async () => {
    const short = await open();
    short.s.progress = 1;
    short.ride(30);
    useRide.getState().requestEnd();
    expect(useRide.getState().confirmingEnd).toBe(false);
    expect(short.s.commands).toEqual([{ do: "finish" }]);
    expect(useRide.getState().phase).toBe("finished");
    expect(useRide.getState().upload).toEqual({ state: "tooShort" });

    mockApi({});
    const long = await open();
    long.s.progress = 1;
    long.ride(90);
    useRide.getState().requestEnd();
    expect(useRide.getState().confirmingEnd).toBe(true);
    useRide.getState().keepRiding();
    expect(long.s.commands).toEqual([]);
    useRide.getState().requestEnd();
    useRide.getState().confirmEnd();
    expect(long.s.commands).toEqual([{ do: "finish" }]);
    expect(useRide.getState().phase).toBe("finished");
  });

  it("uploads a finished ride as the activity and then its FIT, and shows the replan", async () => {
    const calls = mockApi({
      "PUT /api/activities/:id": {},
      "PUT /api/fit/:id": {},
    });
    // mockApi keys by exact path: answer any id.
    const fetchStub = globalThis.fetch as unknown as { mockImplementation: (f: (url: string, init: RequestInit) => Promise<Response>) => void };
    fetchStub.mockImplementation(async (url, init) => {
      calls.push({ method: init.method ?? "GET", path: url, body: typeof init.body === "string" ? JSON.parse(init.body) : init.body });
      const messages = url.startsWith("/api/activities/") ? ["Tomorrow eases to Endurance 60."] : [];
      return new Response(JSON.stringify(url.startsWith("/api/fit/") ? { key: "k", uploads: {}, fit: "scored", messages } : { changed: [], messages }), { status: 200 });
    });
    const { s, ride } = await open();
    s.progress = 1;
    await useRide.getState().connect(0);
    ride(120);
    useRide.getState().requestEnd();
    useRide.getState().confirmEnd();
    await expect.poll(() => useRide.getState().upload.state).toBe("saved");
    expect(calls.map((c) => c.method + " " + c.path.replace(/zephyr-[\w-]+/, "<id>"))).toEqual(["PUT /api/activities/<id>", "PUT /api/fit/<id>"]);
    const activity = (calls[0]!.body as { activity: Record<string, unknown> }).activity;
    expect(activity).toMatchObject({
      source: "zephyr",
      sport: "virtualRide",
      name: "VO2max 5×4",
      startDate: "2027-01-15T08:00:00Z",
      durationSec: 120,
      plannedSessionID: "s1",
      workoutID: "vo2-5x4",
      routeID: "polder-loop",
      routeStartM: 0,
      meanMax: { "1": 400, "60": 230 },
    });
    // The engine's verdicts stay provisional on the device: the backend judges the ride.
    expect(activity.sessionTSS).toBeUndefined();
    expect(activity.compliance).toBeUndefined();
    expect(activity.avgHeartRate).toBeUndefined();
    expect(String(activity.id)).toMatch(/^zephyr-/);
    expect(calls[1]!.path).toBe(`/api/fit/${activity.id}`);
    expect(calls[1]!.body).toBeInstanceOf(ArrayBuffer);
    expect(usePlan.getState().lastChanges).toEqual(["Tomorrow eases to Endurance 60."]);
  });

  it("shows what the backend says the saved ride earned", async () => {
    const moment = (xp: number) => ({
      xp, bonus: "onPlan", bonusXP: 300, level: { number: 3, xp: 2600, startXP: 2500, nextXP: 4500 }, previousLevel: 2,
      unlocks: [{ title: "Yellow paint", symbol: "paintpalette.fill" }], routeBadges: [], achievements: [],
    });
    mockApi({});
    const fetchStub = globalThis.fetch as unknown as { mockImplementation: (f: (url: string) => Promise<Response>) => void };
    fetchStub.mockImplementation(async (url) =>
      new Response(JSON.stringify(url.startsWith("/api/fit/") ? { key: "k", uploads: {}, fit: "scored", messages: [], progress: moment(900) } : { changed: [], messages: [], progress: moment(880) }), { status: 200 }),
    );
    const { s, ride } = await open();
    s.progress = 1;
    await useRide.getState().connect(0);
    ride(120);
    useRide.getState().requestEnd();
    useRide.getState().confirmEnd();
    await expect.poll(() => useRide.getState().upload.state).toBe("saved");
    // The FIT's answer judges the ride again from the file, so its figures stand.
    const upload = useRide.getState().upload;
    expect(upload.state === "saved" && upload.progress?.xp).toBe(900);
  });

  it("keeps a ride that failed to upload, with Try again and its FIT to download", async () => {
    let failing = true;
    const calls: string[] = [];
    mockApi({});
    (globalThis.fetch as unknown as { mockImplementation: (f: (url: string, init: RequestInit) => Promise<Response>) => void }).mockImplementation(async (url, init) => {
      calls.push(`${init.method} ${url.split("/")[2]}`);
      if (failing && url.startsWith("/api/fit/")) return new Response("{}", { status: 503 });
      return new Response(JSON.stringify({ changed: [], messages: [], key: "k", uploads: {}, fit: "scored" }), { status: 200 });
    });
    const { s, ride } = await open();
    s.progress = 1;
    await useRide.getState().connect(0);
    ride(90);
    useRide.getState().confirmEnd();
    await expect.poll(() => useRide.getState().upload.state).toBe("failed");
    expect(useRide.getState().fitFile()?.length).toBe(12);
    failing = false;
    await useRide.getState().save();
    expect(useRide.getState().upload.state).toBe("saved");
    // The activity went once; only the FIT was tried again.
    expect(calls).toEqual(["PUT activities", "PUT fit", "PUT fit"]);
  });

  it("keeps a ride on a power you set out of the training until Save anyway", async () => {
    const calls = mockApi({});
    const { s, ride } = await open(false);
    s.progress = 1;
    ride(90);
    useRide.getState().confirmEnd();
    expect(useRide.getState().upload).toEqual({ state: "manual" });
    expect(calls).toEqual([]);
  });

  it("follows the ERG target on manual power during a workout", async () => {
    const { s, ride } = await open();
    s.progress = 1;
    ride(5);
    expect(s.manual).toBe(150);
    s.status = { isErg: true, player: { intervals: [], currentIndex: 1, timeLeftInInterval: 200, timeLeft: 1500, targetWatts: 288, ergWatts: 288, nextTargetWatts: 125, isFinished: false, totalSec: 2700 } };
    ride(1);
    expect(s.manual).toBe(288);
    s.status = { isErg: false, player: s.status.player };
    ride(1);
    expect(s.manual).toBe(150);
  });
});

describe("what the ride sends", () => {
  it("starts the host with the workout's indoor steps, its planned load and session, waiting for the world", () => {
    useFixtureCatalog();
    const setup = rideSetup(context(), { name: "Polder Loop" }, Date.UTC(2026, 11, 30, 12));
    expect(setup).toMatchObject({ startM: 0, ftp: 250, kg: 72, thresholdHR: 170, worldReady: false, day: 9494, worldRiders: true });
    expect(setup).not.toHaveProperty("pacer");
    const workout = setup.workout as Record<string, unknown>;
    expect(workout).toMatchObject({ id: "vo2-5x4", name: "VO2max 5×4", endsOnFailure: false, sessionID: "s1" });
    expect((workout.steps as unknown[]).length).toBeGreaterThan(3);
    expect(activityFrom(SUMMARY, context(false), "zephyr-x")).not.toHaveProperty("plannedSessionID");
  });
});
