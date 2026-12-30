import type { Profile } from "@zephyr/api";
import { create } from "zustand";
import { api, failureText } from "../lib/api";
import { toast } from "./toast";

interface ProfileState {
  profile: Profile | null;
  error: string | null;
  loading: boolean;
  load: () => Promise<void>;
  /** Field-level writes, each stamped now so it wins over older writes from other devices. */
  save: (fields: Record<string, unknown>) => Promise<boolean>;
  reset: () => void;
}

export const useProfile = create<ProfileState>((set) => ({
  profile: null,
  error: null,
  loading: false,
  load: async () => {
    set({ loading: true, error: null });
    try {
      set({ profile: await api<Profile>("/profile"), loading: false });
    } catch (err) {
      set({ error: failureText(err), loading: false });
    }
  },
  save: async (fields) => {
    const now = Date.now();
    const body = { fields: Object.fromEntries(Object.entries(fields).map(([k, value]) => [k, { value, updatedAt: now }])) };
    try {
      set({ profile: await api<Profile>("/profile", { method: "PATCH", body }) });
      return true;
    } catch (err) {
      toast(failureText(err), "danger");
      return false;
    }
  },
  reset: () => set({ profile: null, error: null }),
}));

/** A profile field's value, or `fallback` when it was never set. */
export function field<T>(profile: Profile | null, name: string, fallback: T): T {
  const f = profile?.fields[name];
  return f === undefined || f.value === null || f.value === undefined ? fallback : (f.value as T);
}
