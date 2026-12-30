// The routes Zephyr Ride offers, as its server answers them (`GET /api/world/routes`, the baked level's library): the
// list needs no engine, which loads only once a ride opens.
import type { WorldRoute } from "@zephyr/api";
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
