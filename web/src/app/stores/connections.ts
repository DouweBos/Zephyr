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

const REASONS: Record<string, string> = {
  access_denied: "You didn't allow Zephyr access.",
  invalid_state: "That sign-in expired. Try Connect again.",
};

/** The callback's `?status=&provider=&reason=` as a toast, then off the URL so a reload doesn't repeat it. */
export function takeOAuthResult(providerName: (id: string) => string): void {
  const q = new URLSearchParams(window.location.search);
  const status = q.get("status");
  const id = q.get("provider");
  if (!status || !id) return;
  const name = providerName(id);
  if (status === "connected") toast(`Connected to ${name}.`, "success");
  else toast(REASONS[q.get("reason") ?? ""] ?? `Couldn't connect to ${name}. Try again.`, "danger");
  window.history.replaceState(null, "", window.location.pathname);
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
  /** The provider's sign-in opens in this tab; the backend's callback returns to `/app/connections`. */
  connect: async (id) => {
    set({ busy: id });
    try {
      const { url } = await api<{ url: string }>(`/providers/${id}/authorize`, { method: "POST", body: { client: "web" } });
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
