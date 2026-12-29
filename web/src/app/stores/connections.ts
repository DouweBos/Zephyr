import type { ProviderLink } from "@zephyr/api";
import { create } from "zustand";
import { api, failureText } from "../lib/api";
import { toast } from "./toast";

interface ConnectionsState {
  links: ProviderLink[] | null;
  error: string | null;
  loading: boolean;
  busy: string | null;
  load: () => Promise<void>;
  connect: (id: string) => Promise<void>;
  disconnect: (id: string) => Promise<void>;
}

export const useConnections = create<ConnectionsState>((set, get) => ({
  links: null,
  error: null,
  loading: false,
  busy: null,
  load: async () => {
    set({ loading: true, error: null });
    try {
      set({ links: await api<ProviderLink[]>("/providers"), loading: false });
    } catch (err) {
      set({ error: failureText(err), loading: false });
    }
  },
  /** The provider's sign-in opens in this tab. */
  connect: async (id) => {
    set({ busy: id });
    try {
      const { url } = await api<{ url: string }>(`/providers/${id}/authorize`, { method: "POST" });
      window.location.assign(url);
    } catch (err) {
      toast(failureText(err), "danger");
      set({ busy: null });
    }
  },
  disconnect: async (id) => {
    set({ busy: id });
    try {
      await api(`/providers/${id}`, { method: "DELETE" });
      await get().load();
      toast("Disconnected.", "success");
    } catch (err) {
      toast(failureText(err), "danger");
    } finally {
      set({ busy: null });
    }
  },
}));
