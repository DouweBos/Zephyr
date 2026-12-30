import type { CustomWorkoutView as CustomWorkout } from "@zephyr/api";
import { create } from "zustand";
import { api, failureText } from "../lib/api";
import { useCatalog } from "./catalog";
import { toast } from "./toast";

interface WorkoutsState {
  workouts: CustomWorkout[] | null;
  error: string | null;
  loading: boolean;
  load: () => Promise<void>;
  save: (id: string, body: { name: string; notation: string; notes: string }) => Promise<CustomWorkout | null>;
  remove: (id: string) => Promise<boolean>;
  reset: () => void;
}

/** The rider's own workouts, registered with the library so sessions swapped for one show its name. */
export const useWorkouts = create<WorkoutsState>((set, get) => ({
  workouts: null,
  error: null,
  loading: false,
  load: async () => {
    set({ loading: true, error: null });
    try {
      const { workouts } = await api<{ workouts: CustomWorkout[] }>("/workouts");
      useCatalog.getState().register(workouts);
      set({ workouts, loading: false });
    } catch (err) {
      set({ error: failureText(err), loading: false });
    }
  },
  save: async (id, body) => {
    try {
      const saved = await api<CustomWorkout>(`/workouts/${id}`, { method: "PUT", body });
      const rest = (get().workouts ?? []).filter((w) => w.id !== id);
      const workouts = [...rest, saved].sort((a, b) => a.name.localeCompare(b.name));
      useCatalog.getState().register([saved]);
      set({ workouts });
      return saved;
    } catch (err) {
      toast(failureText(err), "danger");
      return null;
    }
  },
  remove: async (id) => {
    try {
      await api(`/workouts/${id}`, { method: "DELETE" });
      set({ workouts: (get().workouts ?? []).filter((w) => w.id !== id) });
      return true;
    } catch (err) {
      toast(failureText(err), "danger");
      return false;
    }
  },
  reset: () => set({ workouts: null, error: null }),
}));

export const newWorkoutId = () => `custom-${crypto.randomUUID()}`;
