import type { CustomWorkoutView, ServedCatalog } from "@zephyr/api";
import { create } from "zustand";
import { api, failureText } from "../lib/api";
import type { PlannedSession } from "../lib/engine";
import { ServedLibrary, type ServedWorkout } from "../lib/library";

interface CatalogState {
  library: ServedLibrary | null;
  error: string | null;
  loading: boolean;
  load: () => Promise<void>;
  /** The rider's own workouts, found by id like any other. */
  register: (workouts: readonly CustomWorkoutView[]) => void;
}

/** The public workout catalog, every workout expanded by the backend, so names, steps and load match the apps. */
export const useCatalog = create<CatalogState>((set, get) => ({
  library: null,
  error: null,
  loading: false,
  load: async () => {
    if (get().loading || get().library) return;
    set({ loading: true, error: null });
    try {
      const catalog = await api<ServedCatalog>("/catalog", { auth: false });
      set({ library: new ServedLibrary(catalog), loading: false });
    } catch (err) {
      set({ error: failureText(err), loading: false });
    }
  },
  register: (workouts) => {
    const lib = get().library;
    if (!lib) return;
    lib.register(workouts);
    set({ library: lib });
  },
}));

export interface SessionInfo {
  name: string;
  isRide: boolean;
  templateId: string;
  category?: string;
  template?: ServedWorkout;
  variant?: "indoor" | "outdoor";
}

/** What a planned session is, from the library: its name, kind and template. */
export function sessionInfo(lib: ServedLibrary | null, session: PlannedSession): SessionInfo {
  if ("ride" in session.kind) {
    const { templateID, variant } = session.kind.ride;
    const template = lib?.template(templateID);
    return { name: template?.name ?? "Ride", isRide: true, templateId: templateID, category: template?.category, template, variant };
  }
  const id = session.kind.strength.templateID;
  return { name: lib?.strengthSession(id)?.name ?? "Strength", isRide: false, templateId: id };
}
