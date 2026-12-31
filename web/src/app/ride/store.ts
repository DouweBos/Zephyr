// Zephyr Ride in the browser: one ride at a time, loading, riding, paused and finished, and its upload to the
// backend as the apps upload theirs (the activity, then its FIT). The engine does the riding; this keeps the HUD's
// copy of its numbers and turns the rider's controls into its commands.
import type { FitUploadAnswer, ProgressMoment, ReplanAnswer } from "@zephyr/api";
import { fromMs } from "@zephyr/engine/src/core/calendar";
import { create } from "zustand";
import { api, failureText } from "../lib/api";
import type { PlannedSession } from "../lib/engine";
import type { ServedWorkout } from "../lib/library";
import { afterReplan } from "../stores/plan";
import type { HostEvent, HostStatus, HudNumbers, RideDriver, RideSummary } from "./driver";

export interface RideContext {
  routeId: string;
  routeName: string;
  ftp: number;
  kg: number;
  thresholdHR: number;
  workout?: { template: ServedWorkout; session?: PlannedSession & { id?: string } };
  sessionId?: string;
  /** The pacer whose group the ride starts in (`?pacer=<id>`). */
  pacerId?: number;
}

export type RidePhase = "idle" | "loading" | "unavailable" | "waiting" | "riding" | "paused" | "finished";

export type Upload =
  | { state: "none" }
  /** Under a minute: nothing to save. */
  | { state: "tooShort" }
  /** Ridden on the keyboard's power alone: kept out of the training unless the rider saves it. */
  | { state: "manual" }
  | { state: "saving" }
  /** `progress`: what the backend says the ride earned, from its upload's answer. */
  | { state: "saved"; activityId: string; progress?: ProgressMoment }
  | { state: "failed"; message: string };

interface RideStore {
  phase: RidePhase;
  /** Before the ride exists: starting the engine, then building the island. */
  stage: "starting" | "building";
  progress: number;
  error: string | null;
  /** Why the last device didn't connect; kept apart from the world's error, which every tick refreshes. */
  deviceError: string | null;
  context: RideContext | null;
  numbers: HudNumbers | null;
  status: HostStatus;
  profile: number[];
  /** Manual power in place of a trainer, and its watts. */
  manual: boolean;
  watts: number;
  camera: number;
  /** Bits of the connected devices, by role. */
  devices: number;
  confirmingEnd: boolean;
  summary: RideSummary | null;
  activity: Record<string, unknown> | null;
  upload: Upload;
  open: (context: RideContext, opener: () => Promise<RideDriver>) => Promise<void>;
  tick: () => void;
  togglePause: () => void;
  requestEnd: () => void;
  confirmEnd: () => void;
  keepRiding: () => void;
  setPower: (watts: number) => void;
  nudgePower: (by: number) => void;
  setCamera: (mode: number) => void;
  connect: (role: number) => Promise<void>;
  disconnect: (role: number) => void;
  save: () => Promise<void>;
  fitFile: () => Uint8Array | null;
  close: () => void;
}

/** The profile under the HUD samples the route this often. */
export const PROFILE_STEP_M = 50;
/** A ride saves once it has run this long, as the engine's summary does. */
const SAVES_AFTER_S = 60;
const DAY_MS = 86_400_000;

let driver: RideDriver | null = null;
/** What's been uploaded of the finished ride, so Try again sends only the rest. */
let sent = { activity: false, fit: false };
/** The latest upload answer's progress: the FIT's judges the ride again, so it replaces the activity's. */
let earned: ProgressMoment | undefined;
/** Whether a trainer or power meter supplied power at any point, or only the manual power. */
let rodeOnDevice = false;
let fit: Uint8Array | null = null;

export const rpmFor = (watts: number) => (watts > 0 ? Math.round(80 + Math.min(20, watts / 30)) : 0);

/** The ride's setup as the apps send it to the engine's host (`ZephyrRideSession.setup`). */
export function rideSetup(context: RideContext, route: unknown, now = Date.now()): Record<string, unknown> {
  const setup: Record<string, unknown> = {
    route,
    startM: 0,
    ftp: context.ftp,
    kg: context.kg,
    thresholdHR: context.thresholdHR,
    day: Math.floor((now - Date.UTC(2001, 0, 1)) / DAY_MS),
    worldReady: false,
    // The world's riders come out round every ride; events have their own field.
    worldRiders: true,
  };
  if (context.pacerId !== undefined) setup.pacer = context.pacerId;
  const w = context.workout;
  if (w) {
    const workout: Record<string, unknown> = {
      id: w.template.id,
      name: w.template.name,
      steps: w.template.indoor.steps,
      endsOnFailure: w.template.test === "ramp",
      plannedTSS: w.session?.plannedTSS ?? w.template.indoor.tss,
    };
    if (context.sessionId) workout.sessionID = context.sessionId;
    setup.workout = workout;
  }
  return setup;
}

/** The engine's summary as the backend's Activity, as the apps upload it: raw data and what it rode. */
export function activityFrom(summary: RideSummary, context: RideContext, id: string): Record<string, unknown> {
  const a = summary.activity;
  const meanMax: Record<string, number> = {};
  for (const b of a.meanMax ?? []) meanMax[String(b.seconds)] = Math.max(meanMax[String(b.seconds)] ?? 0, b.watts);
  const out: Record<string, unknown> = {
    id,
    source: "zephyr",
    name: a.name,
    sport: "virtualRide",
    startDate: fromMs(a.start * 1000),
    durationSec: a.durationSec,
    movingSec: a.movingSec,
    distanceM: a.distanceM,
    elevationM: a.elevationM,
    avgPower: a.avgPower,
    normalizedPower: a.normalizedPower,
    avgHeartRate: a.avgHeartRate,
    maxHeartRate: a.maxHeartRate,
    avgCadence: a.avgCadence,
    kilojoules: a.kilojoules,
    streams: a.streams,
    laps: a.laps,
    tss: a.tss,
    meanMax: a.meanMax ? meanMax : undefined,
    plannedSessionID: context.sessionId,
    routeID: context.routeId,
    routeStartM: context.routeId ? 0 : undefined,
    workoutID: context.workout?.template.id,
    gearChanges: a.gearChanges,
    powerSource: a.powerSource,
    devices: a.devices,
  };
  // The engine's compliance, session load and segment times are provisional: the backend judges the ride itself, and
  // reads the efforts only for their ERG marks.
  if (summary.segmentEfforts?.length) out.segmentEfforts = summary.segmentEfforts;
  return Object.fromEntries(Object.entries(out).filter(([, v]) => v !== undefined && v !== null));
}

const initial = {
  phase: "idle" as RidePhase,
  stage: "starting" as const,
  progress: 0,
  error: null,
  deviceError: null,
  context: null,
  numbers: null,
  status: {},
  profile: [],
  manual: true,
  watts: 0,
  camera: 0,
  devices: 0,
  confirmingEnd: false,
  summary: null,
  activity: null,
  upload: { state: "none" } as Upload,
};

export const useRide = create<RideStore>((set, get) => ({
  ...initial,

  open: async (context, opener) => {
    get().close();
    sent = { activity: false, fit: false };
    earned = undefined;
    rodeOnDevice = false;
    fit = null;
    // A manual power to start on: an easy 60% of FTP, in tens.
    set({ ...initial, phase: "loading", context, watts: Math.round((context.ftp * 0.6) / 10) * 10 });
    try {
      const d = await opener();
      if (get().context !== context) return d.close();
      driver = d;
      d.onTick = () => get().tick();
      d.setManual(get().watts, rpmFor(get().watts));
      set({ phase: "waiting", stage: "building", profile: d.profile(PROFILE_STEP_M) });
      get().tick();
    } catch (e) {
      if (get().context !== context) return;
      set({ phase: "unavailable", error: String((e as Error)?.message ?? e) });
    }
  },

  tick: () => {
    const d = driver;
    if (!d) return;
    const progress = d.progress();
    let n = d.numbers();
    if (n && !n.worldReady && progress >= 1) d.worldLoaded();
    const status = d.status();
    const { manual, watts } = get();
    if (manual) {
      // A trainer in ERG holds the target; manual power does the same while a workout's ERG holds.
      const erg = status.isErg ? status.player?.ergWatts : null;
      const w = erg ?? watts;
      d.setManual(w, rpmFor(w));
    }
    for (const e of d.events()) if (e.type === "finished") finished(set, get, (e as Extract<HostEvent, { type: "finished" }>).summary);
    n = d.numbers();
    if (n && n.phase === 1 && (n.devices & 0b11) !== 0 && !manual) rodeOnDevice = true;
    const phase: RidePhase = !n ? get().phase : n.phase === 2 ? "finished" : n.phase === 1 ? (n.paused ? "paused" : "riding") : "waiting";
    set({ numbers: n, status, progress, devices: n?.devices ?? 0, phase, error: d.worldError() });
  },

  togglePause: () => {
    const { phase } = get();
    if (phase !== "riding" && phase !== "paused") return;
    driver?.command({ do: "pause" });
    get().tick();
  },

  requestEnd: () => {
    const n = get().numbers;
    if (!driver || get().phase === "finished") return;
    // Under a minute nothing would be saved, so there's nothing to ask about.
    if (!n || n.seconds < SAVES_AFTER_S) return get().confirmEnd();
    set({ confirmingEnd: true });
  },

  confirmEnd: () => {
    set({ confirmingEnd: false });
    if (!driver) return;
    if (get().phase === "waiting" || get().phase === "loading") {
      set({ phase: "finished", upload: { state: "tooShort" } });
      return;
    }
    driver.command({ do: "finish" });
    get().tick();
  },

  keepRiding: () => set({ confirmingEnd: false }),

  setPower: (w) => {
    const watts = Math.max(0, Math.min(1500, Math.round(w)));
    set({ watts });
    if (get().manual) driver?.setManual(watts, rpmFor(watts));
  },

  nudgePower: (by) => get().setPower(get().watts + by),

  setCamera: (mode) => {
    const camera = ((mode % 6) + 6) % 6;
    set({ camera });
    driver?.setCamera(camera);
  },

  connect: async (role) => {
    const d = driver;
    if (!d) return;
    set({ deviceError: null });
    try {
      await d.bluetooth.connect(role);
      // A trainer or power meter takes over from the manual power.
      if (role <= 1 && get().manual) {
        set({ manual: false });
        d.clearManual();
      }
    } catch (e) {
      // The rider closing the browser's device chooser isn't a failure worth a word.
      if ((e as Error)?.name !== "NotFoundError") set({ deviceError: `Couldn't connect: ${String((e as Error)?.message ?? e)}` });
    }
    get().tick();
  },

  disconnect: (role) => {
    driver?.bluetooth.disconnect(role);
    if (role <= 1 && !driver?.bluetooth.connected(0) && !driver?.bluetooth.connected(1)) {
      set({ manual: true });
      driver?.setManual(get().watts, rpmFor(get().watts));
    }
    get().tick();
  },

  save: async () => {
    const { activity, upload } = get();
    if (!activity || upload.state === "saving" || upload.state === "saved") return;
    set({ upload: { state: "saving" } });
    const id = activity.id as string;
    const messages: string[] = [];
    try {
      if (!sent.activity) {
        const answer = await api<ReplanAnswer>(`/activities/${encodeURIComponent(id)}`, { method: "PUT", body: { activity } });
        messages.push(...answer.messages);
        earned = answer.progress ?? earned;
        sent.activity = true;
      }
      if (!sent.fit && fit && fit.length > 0) {
        const bytes = new Uint8Array(fit);
        const answer = await api<FitUploadAnswer>(`/fit/${encodeURIComponent(id)}`, { method: "PUT", raw: { data: bytes.buffer, type: "application/vnd.ant.fit" } });
        messages.push(...(answer.messages ?? []));
        earned = answer.progress ?? earned;
      }
      sent.fit = true;
      set({ upload: earned ? { state: "saved", activityId: id, progress: earned } : { state: "saved", activityId: id } });
      await afterReplan(messages);
    } catch (e) {
      set({ upload: { state: "failed", message: failureText(e) } });
    }
  },

  fitFile: () => fit,

  close: () => {
    driver?.close();
    driver = null;
    set({ ...initial });
  },
}));

function finished(set: (s: Partial<RideStore>) => void, get: () => RideStore, summary: RideSummary | null) {
  const context = get().context;
  if (!summary || !context) {
    set({ phase: "finished", summary: null, upload: { state: "tooShort" } });
    return;
  }
  fit = driver?.fit() ?? null;
  const id = `zephyr-${crypto.randomUUID()}`;
  const activity = activityFrom(summary, context, id);
  set({ phase: "finished", summary, activity, upload: rodeOnDevice ? { state: "none" } : { state: "manual" } });
  if (rodeOnDevice) void get().save();
}
