import type { StrengthView } from "@zephyr/api";
import { create } from "zustand";
import { api, failureText } from "../lib/api";

interface StrengthState {
  data: StrengthView | null;
  error: string | null;
  loading: boolean;
  load: () => Promise<void>;
  reset: () => void;
}

/** The rider's last sets and next targets (`/api/strength`); the library reads on without them. */
export const useStrength = create<StrengthState>((set, get) => ({
  data: null,
  error: null,
  loading: false,
  load: async () => {
    if (get().loading) return;
    set({ loading: true, error: null });
    try {
      set({ data: await api<StrengthView>("/strength"), loading: false });
    } catch (err) {
      set({ error: failureText(err), loading: false });
    }
  },
  reset: () => set({ data: null, error: null, loading: false }),
}));
