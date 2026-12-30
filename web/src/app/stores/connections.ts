import type { PlanCalendarAnswer, PlanSendAnswer, ProviderLink, ReplanAnswer, RideBackfillAnswer, RideImportAnswer } from "@zephyr/api";
import { create } from "zustand";
import { useSession } from "../auth/session";
import { api, failureText } from "../lib/api";
import { afterReplan, onPlanChange } from "./plan";
import { toast } from "./toast";

/** intervals.icu gets the last 90 days of Zephyr rides once, offered on first connecting, as the apps offer it. */
export const PAST_RIDES_DAYS = 90;
const CALENDAR_KEY = "zephyr.calendarProviders";
const OFFERED_KEY = "zephyr.pastRidesOffered";
/** Rides from this far back come in on Import rides, as the apps' import reaches. */
const IMPORT_DAYS = 90;

interface ConnectionsState {
  links: ProviderLink[] | null;
  error: string | null;
  loading: boolean;
  busy: string | null;
  /** Calendars this browser keeps in step with the plan (device-only, as on the Mac and iPhone). */
  calendars: string[];
  /** The provider offered the last 90 days of rides, until the rider answers. */
  pastRidesOffer: string | null;
  lastImport: number | null;
  load: () => Promise<void>;
  connect: (id: string) => Promise<void>;
  disconnect: (id: string) => Promise<void>;
  sendWeek: () => Promise<void>;
  sendSession: (sessionId: string, provider: string) => Promise<void>;
  importRides: () => Promise<void>;
  importFile: (file: File) => Promise<boolean>;
  setCalendar: (id: string, on: boolean) => Promise<void>;
  uploadPastRides: () => Promise<void>;
  declinePastRides: () => void;
}

const REASONS: Record<string, string> = {
  access_denied: "You didn't allow Zephyr access.",
  invalid_state: "That sign-in expired. Try Connect again.",
};

const providerName = (id: string) => useSession.getState().config?.providers.find((p) => p.id === id)?.name ?? id;
const capable = (id: string, capability: string) =>
  useSession.getState().config?.providers.find((p) => p.id === id)?.capabilities.includes(capability) ?? false;

function stored(key: string): string[] {
  try {
    const value = JSON.parse(localStorage.getItem(key) ?? "[]") as unknown;
    return Array.isArray(value) ? value.filter((v): v is string => typeof v === "string") : [];
  } catch {
    return [];
  }
}
const store = (key: string, values: string[]) => localStorage.setItem(key, JSON.stringify(values));

/** The callback's `?status=&provider=&reason=` as a toast, then off the URL so a reload doesn't repeat it. */
export function takeOAuthResult(name: (id: string) => string = providerName): void {
  const q = new URLSearchParams(window.location.search);
  const status = q.get("status");
  const id = q.get("provider");
  if (!status || !id) return;
  if (status === "connected") {
    toast(`Connected to ${name(id)}.`, "success");
    offerPastRides(id);
  } else toast(REASONS[q.get("reason") ?? ""] ?? `Couldn't connect to ${name(id)}. Try again.`, "danger");
  window.history.replaceState(null, "", window.location.pathname);
}

function offerPastRides(id: string): void {
  if (id !== "intervals") return;
  const offered = stored(OFFERED_KEY);
  if (offered.includes(id)) return;
  store(OFFERED_KEY, [...offered, id]);
  useConnections.setState({ pastRidesOffer: id });
}

const plural = (n: number, word: string) => `${n} ${word}${n === 1 ? "" : "s"}`;

export const useConnections = create<ConnectionsState>((set, get) => ({
  links: null,
  error: null,
  loading: false,
  busy: null,
  calendars: stored(CALENDAR_KEY),
  pastRidesOffer: null,
  lastImport: null,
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
      const calendars = get().calendars.filter((c) => c !== id);
      store(CALENDAR_KEY, calendars);
      set({ calendars });
      await get().load();
      toast("Disconnected.", "success");
    } catch (err) {
      toast(failureText(err), "danger");
    } finally {
      set({ busy: null });
    }
  },
  /** Garmin gets every ride of the next 7 days and Zwift the indoor ones; a calendar the rider opted into is synced too. */
  sendWeek: async () => {
    set({ busy: "send" });
    try {
      const { deliveries } = await api<PlanSendAnswer>("/plan/send", { method: "POST", body: {} });
      const lines = deliveries.map((d) =>
        d.failed ? `${providerName(d.provider)} didn't answer.` : `Sent ${plural(d.sent, "workout")} to ${providerName(d.provider)}.`,
      );
      for (const id of get().calendars) {
        const answer = await syncCalendar(id, true);
        if (answer) lines.push(`Put ${plural(answer.sent, "workout")} on ${providerName(id)}.`);
      }
      toast(lines.length ? lines.join(" ") : "No connected service takes workouts.", deliveries.some((d) => d.failed) ? "warning" : "success");
    } catch (err) {
      toast(failureText(err), "danger");
    } finally {
      set({ busy: null });
    }
  },
  sendSession: async (sessionId, provider) => {
    set({ busy: `send-${provider}` });
    try {
      const { deliveries } = await api<PlanSendAnswer>("/plan/send", { method: "POST", body: { provider, sessionIds: [sessionId] } });
      const sent = deliveries[0]?.sent ?? 0;
      toast(sent > 0 ? `Sent to ${providerName(provider)}.` : `${providerName(provider)} didn't take it.`, sent > 0 ? "success" : "warning");
    } catch (err) {
      toast(failureText(err), "danger");
    } finally {
      set({ busy: null });
    }
  },
  /** Each connected service's rides since three months ago, pulled, scored and replanned by the backend. */
  importRides: async () => {
    set({ busy: "import" });
    const after = Math.floor(Date.now() / 1000) - IMPORT_DAYS * 86_400;
    let added = 0;
    const messages: string[] = [];
    try {
      for (const link of (get().links ?? []).filter((l) => l.connected && capable(l.id, "activities"))) {
        try {
          const answer = await api<ReplanAnswer>(`/providers/${link.id}/import`, { method: "POST", body: { after } });
          added += answer.added ?? 0;
          messages.push(...answer.messages);
        } catch (err) {
          toast(`${providerName(link.id)}: ${failureText(err)}`, "danger");
        }
      }
      set({ lastImport: Date.now() });
      toast(added > 0 ? `Imported ${plural(added, "ride")}.` : "No new rides.", "success");
      await afterReplan(messages);
    } finally {
      set({ busy: null });
    }
  },
  /** A .fit, .gpx or .tcx file into the history; Today's banner then says what the replan changed. */
  importFile: async (file) => {
    set({ busy: "file" });
    try {
      const answer = await api<RideImportAnswer>(`/activities/import?fileName=${encodeURIComponent(file.name)}`, {
        method: "POST",
        raw: { data: await file.arrayBuffer(), type: "application/octet-stream" },
      });
      const name = (answer.activity as { name?: string } | undefined)?.name ?? "the ride";
      toast(answer.added ? `Imported ${name}.` : `${name} was already in your rides; updated it.`, "success");
      set({ lastImport: Date.now() });
      await afterReplan(answer.messages);
      return true;
    } catch (err) {
      toast(failureText(err), "danger");
      return false;
    } finally {
      set({ busy: null });
    }
  },
  /** On puts the coming week on the calendar; off takes Zephyr's entries back off. */
  setCalendar: async (id, on) => {
    set({ busy: `calendar-${id}` });
    const answer = await syncCalendar(id, on);
    if (answer) {
      const calendars = on ? [...new Set([...get().calendars, id])] : get().calendars.filter((c) => c !== id);
      store(CALENDAR_KEY, calendars);
      set({ calendars });
      toast(on ? `Put ${plural(answer.sent, "workout")} on ${providerName(id)}.` : `Took Zephyr's workouts off ${providerName(id)}.`, "success");
    }
    set({ busy: null });
  },
  uploadPastRides: async () => {
    const id = get().pastRidesOffer;
    if (!id) return;
    set({ pastRidesOffer: null, busy: "backfill" });
    try {
      const r = await api<RideBackfillAnswer>(`/providers/${id}/backfill`, { method: "POST", body: { days: PAST_RIDES_DAYS } });
      const sent = r.sent + r.already;
      toast(
        sent === 0
          ? `No Zephyr rides from the last ${PAST_RIDES_DAYS} days to send to ${providerName(id)}.`
          : `Sent ${plural(sent, "ride")} from the last ${PAST_RIDES_DAYS} days to ${providerName(id)}.` +
              (r.failed > 0 ? ` ${r.failed} didn't go; they're not retried.` : ""),
        "success",
      );
    } catch (err) {
      toast(failureText(err), "danger");
    } finally {
      set({ busy: null });
    }
  },
  declinePastRides: () => set({ pastRidesOffer: null }),
}));

async function syncCalendar(id: string, on: boolean): Promise<PlanCalendarAnswer | null> {
  try {
    return await api<PlanCalendarAnswer>(`/plan/calendar/${id}`, { method: "PUT", body: { on } });
  } catch (err) {
    toast(`${providerName(id)}: ${failureText(err)}`, "danger");
    return null;
  }
}

// A plan change from this browser keeps the calendars it opted into in step, quietly, as the apps do after a replan.
onPlanChange(() => {
  for (const id of useConnections.getState().calendars) {
    void api(`/plan/calendar/${id}`, { method: "PUT", body: { on: true } }).catch(() => undefined);
  }
});
