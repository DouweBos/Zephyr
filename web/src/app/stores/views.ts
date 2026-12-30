// The read-only views the backend computes per request: Today, Progress, achievements, activities, sample plans.
import type { ActivityBrief, Progression, ProgressRange, ProgressView, SamplePlansView, TodayView } from "@zephyr/api";
import { create } from "zustand";
import { api, failureText } from "../lib/api";
import { onPlanChange } from "./plan";
import { useProfile } from "./profile";

interface Loadable<T> {
  data: T | null;
  error: string | null;
  loading: boolean;
}

const idle = { data: null, error: null, loading: false };

function loader<T>(set: (s: Partial<Loadable<T>>) => void, path: () => string, auth = true) {
  return async (opts: { silent?: boolean } = {}) => {
    if (!opts.silent) set({ loading: true, error: null });
    try {
      set({ data: await api<T>(path(), { auth }), loading: false, error: null });
    } catch (err) {
      if (!opts.silent) set({ error: failureText(err), loading: false });
    }
  };
}

type Store<T> = Loadable<T> & { load: (opts?: { silent?: boolean }) => Promise<void>; reset: () => void };

export const useToday = create<Store<TodayView>>((set) => ({
  ...idle,
  load: loader<TodayView>(set, () => "/today"),
  reset: () => set(idle),
}));

export const useAchievements = create<Store<Progression>>((set) => ({
  ...idle,
  load: loader<Progression>(set, () => "/achievements"),
  reset: () => set(idle),
}));

export const useActivities = create<Store<{ activities: { id: string; startedAt: string | null; source: string | null; summary: ActivityBrief | null }[] }>>(
  (set) => ({
    ...idle,
    load: loader(set, () => "/activities"),
    reset: () => set(idle),
  }),
);

interface ProgressState extends Store<ProgressView> {
  range: ProgressRange;
  setRange: (range: ProgressRange) => void;
}

export const useProgress = create<ProgressState>((set, get) => ({
  ...idle,
  range: "12w",
  load: loader<ProgressView>(set, () => `/progress?range=${get().range}`),
  setRange: (range) => {
    set({ range });
    void get().load();
  },
  reset: () => set({ ...idle, range: "12w" }),
}));

interface SampleState extends Store<SamplePlansView> {
  hours: number;
  setHours: (hours: number) => void;
}

export const useSamplePlans = create<SampleState>((set, get) => ({
  ...idle,
  hours: 8,
  load: loader<SamplePlansView>(
    set,
    () => `/sample-plans?hours=${get().hours}&tz=${encodeURIComponent(Intl.DateTimeFormat().resolvedOptions().timeZone)}`,
    false,
  ),
  setHours: (hours) => {
    set({ hours });
    void get().load();
  },
  reset: () => set(idle),
}));

// Any plan change makes Today and Progress stale.
onPlanChange(() => {
  if (useToday.getState().data) void useToday.getState().load({ silent: true });
  if (useProgress.getState().data) void useProgress.getState().load({ silent: true });
  // Breaks, nudges and the limiter live in the profile.
  if (useProfile.getState().profile) void useProfile.getState().load();
});
