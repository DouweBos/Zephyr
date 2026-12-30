import { create } from "zustand";

interface NetworkState {
  online: boolean;
  set: (online: boolean) => void;
}

/** The browser's own idea of being online; the offline state covers every screen while it's false. */
export const useNetwork = create<NetworkState>((set) => ({
  online: typeof navigator === "undefined" ? true : navigator.onLine,
  set: (online) => set({ online }),
}));

if (typeof window !== "undefined") {
  window.addEventListener("online", () => useNetwork.getState().set(true));
  window.addEventListener("offline", () => useNetwork.getState().set(false));
}
