// What the plan side needs of Aeolia's routes, climbs and segments, written by ZephyrKit's EventsGoldenTests into
// engine/catalog/world.json (it fails when the file falls behind the world). The world itself stays Swift.
import worldJson from "../../catalog/world.json";

export interface WorldRoute {
  id: string;
  name: string;
  lengthM: number;
  isClassicClimb: boolean;
  /** Route metres at the top of its last KOM, where a summit finish puts the line. */
  summitM?: number;
  /** `Route.smoothedGrade(at: d, ahead: 100)` at d = 0, 100, 200, … below `lengthM`: what lap times are worked out on. */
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
