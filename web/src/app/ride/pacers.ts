// The pacer ladder, from the engine the backend serves the lobby from (engine/src/world/lobby.ts), so the route list
// shows it before the ride engine loads.
import { type Pacer, PACERS } from "@zephyr/engine";
import { type RideRoute, routeById } from "./catalog";

export { type Pacer, PACERS };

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
