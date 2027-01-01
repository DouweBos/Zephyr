// The routes Zephyr Ride offers, as its server answers them (`GET /api/world/routes`, the baked level's library): the
// list needs no engine, which loads only once a ride opens.
import type { WorldClimb, WorldRoute } from "@zephyr/api";
import { create } from "zustand";
import { api, failureText } from "../lib/api";

export type RideRoute = WorldRoute;
export type RouteStyle = WorldRoute["style"];

interface WorldRoutesState {
  routes: RideRoute[] | null;
  error: string | null;
  loading: boolean;
  load: () => Promise<void>;
}

export const useWorldRoutes = create<WorldRoutesState>((set, get) => ({
  routes: null,
  error: null,
  loading: false,
  load: async () => {
    if (get().loading || get().routes) return;
    set({ loading: true, error: null });
    try {
      const { routes } = await api<{ routes: RideRoute[] }>("/world/routes", { auth: false });
      set({ routes, loading: false });
    } catch (err) {
      set({ error: failureText(err), loading: false });
    }
  },
}));

interface WorldClimbsState {
  climbs: WorldClimb[] | null;
  loading: boolean;
  load: () => Promise<void>;
}

/** Summit Isle's climbs in their gates' order (`GET /api/world/climbs`); a new climb ships as data, no web change. */
export const useWorldClimbs = create<WorldClimbsState>((set, get) => ({
  climbs: null,
  loading: false,
  load: async () => {
    if (get().loading || get().climbs) return;
    set({ loading: true });
    try {
      const { climbs } = await api<{ climbs: WorldClimb[] }>("/world/climbs", { auth: false });
      set({ climbs, loading: false });
    } catch {
      // The route grid still lists them; only the section's figures need the server.
      set({ loading: false });
    }
  },
}));

/** The Mac's chips, in its order. */
export const STYLES: { value: RouteStyle | "all"; title: string }[] = [
  { value: "all", title: "All" },
  { value: "flats", title: "Flats" },
  { value: "coast", title: "Coast" },
  { value: "hills", title: "Hills" },
  { value: "alpine", title: "Alpine" },
  { value: "classic", title: "Classic climbs" },
];

/** Where a workout is suggested to ride: flat, so its intervals are the effort. */
export const WORKOUT_ROUTE = "polder-loop";

export function routeById(routes: readonly RideRoute[] | null, id: string): RideRoute | undefined {
  return routes?.find((r) => r.id === id);
}
