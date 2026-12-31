// The pacer ladder, as the server's lobby answers it (`GET /api/world/lobby`), so the route list shows it without the engine.
import type { Lobby, LobbyPacer } from "@zephyr/api";
import { create } from "zustand";
import { api } from "../lib/api";
import { type RideRoute, routeById } from "./catalog";

export type Pacer = LobbyPacer;

interface PacersState {
  pacers: Pacer[] | null;
  loading: boolean;
  load: () => Promise<void>;
}

export const usePacers = create<PacersState>((set, get) => ({
  pacers: null,
  loading: false,
  load: async () => {
    if (get().loading || get().pacers) return;
    set({ loading: true });
    try {
      const lobby = await api<Lobby>("/world/lobby", { auth: false });
      set({ pacers: lobby.pacers, loading: false });
    } catch {
      set({ loading: false });
    }
  },
}));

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

export const pacerById = (pacers: readonly Pacer[] | null, id: number) => pacers?.find((p) => p.id === id);

export const pacerRouteName = (pacer: Pacer, routes: readonly RideRoute[] | null) => routeById(routes, pacer.routeID)?.name ?? pacer.routeID;
