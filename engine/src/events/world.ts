// Aeolia's routes, climbs and segments as the backend serves them (`/api/world/routes`), written from the baked level by
// `zephyr-island world-routes` into engine/catalog/world.json (scripts/bake-level.sh; island's test fails when it's behind).
import worldJson from "../../catalog/world.json";

export type WorldRouteStyle = "flats" | "coast" | "hills" | "alpine" | "classic";

export interface WorldRouteSegment {
  id: string;
  name: string;
  kind: string;
  /** Route metres from its start. */
  startM: number;
  endM: number;
}

export interface WorldRoute {
  id: string;
  name: string;
  style: WorldRouteStyle;
  isLoop: boolean;
  lengthM: number;
  /** Metres climbed round a lap. */
  gainM: number;
  isClassicClimb: boolean;
  /** Route metres at the top of its last KOM, where a summit finish puts the line. */
  summitM?: number;
  /** Heights in metres at 49 even steps round a lap, for a route card's profile. */
  profile: number[];
  segments: WorldRouteSegment[];
  /** `Route::smoothed_grade(d, 100)` at d = 0, 100, 200, … below `lengthM`: what lap times are worked out on. */
  grades: number[];
}

export interface WorldClimb {
  segmentID: string;
  name: string;
}

export interface World {
  routes: WorldRoute[];
  climbs: WorldClimb[];
  segmentIDs: string[];
}

export const aeolia: World = worldJson as World;

export function worldRoute(world: World, id: string): WorldRoute | undefined {
  return world.routes.find((r) => r.id === id);
}
