// The pacer ladder, as the engine has it (ride-engine/crates/sim/src/world_riders/pacers.rs): kept here so the route
// list shows it before the engine loads.
import { type RideRoute, routeById } from "./catalog";

export interface Pacer {
  id: number;
  name: string;
  country: string;
  wattsPerKg: number;
  routeID: string;
}

export const PACERS: Pacer[] = [
  { id: 900, name: "Wren Calloway", country: "NL", wattsPerKg: 1.5, routeID: "polder-ring" },
  { id: 901, name: "Ansel Hart", country: "GB", wattsPerKg: 2.2, routeID: "harbour-loop" },
  { id: 902, name: "Marit Dahl", country: "NO", wattsPerKg: 2.8, routeID: "windmill-run" },
  { id: 903, name: "Oren Vale", country: "US", wattsPerKg: 3.3, routeID: "ridgeway" },
  { id: 904, name: "Juno Pell", country: "BE", wattsPerKg: 3.8, routeID: "lighthouse-loop" },
  { id: 905, name: "Tavi Rook", country: "IT", wattsPerKg: 4.3, routeID: "col-du-vent" },
];

/** A power as a share of FTP named by Coggan's zone it falls in. */
export function zoneName(share: number): string {
  if (share < 0.56) return "Recovery";
  if (share < 0.76) return "Endurance";
  if (share < 0.91) return "Tempo";
  if (share < 1.06) return "Threshold";
  if (share < 1.21) return "VO2max";
  return "Anaerobic";
}

/** What a pacer's pace is for a rider of `ftp` and `kg`. */
export const pacerZone = (pacer: Pacer, ftp: number, kg: number) => zoneName((pacer.wattsPerKg * kg) / Math.max(ftp, 1));

export const pacerById = (id: number) => PACERS.find((p) => p.id === id);

export const pacerRouteName = (pacer: Pacer, routes: readonly RideRoute[] | null) => routeById(routes, pacer.routeID)?.name ?? pacer.routeID;
