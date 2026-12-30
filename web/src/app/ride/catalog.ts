// The routes Zephyr Ride offers, as the engine's workers build them (kept in step by ride_web's catalog test).
import data from "./routes.json";

export type RouteStyle = "flats" | "coast" | "hills" | "alpine" | "classic";

export interface RideRoute {
  id: string;
  name: string;
  style: RouteStyle;
  lengthM: number;
  gainM: number;
  /** Heights in metres at even steps round a lap. */
  profile: number[];
}

export const ROUTES = data.routes as RideRoute[];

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

export function routeById(id: string): RideRoute | undefined {
  return ROUTES.find((r) => r.id === id);
}
