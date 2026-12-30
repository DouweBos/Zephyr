import type { Plan, PlannedSession, PlanOp, PlanOpResult } from "@zephyr/api";
import { create } from "zustand";
import { api, failureText } from "../lib/api";
import { addDays, mondayOf, today } from "../lib/dates";
import type { PlannedSession as EngineSession } from "../lib/engine";
import { capture } from "../lib/telemetry";
import { toast } from "./toast";

export type Applied = Extract<PlanOpResult, { applied: true }>;

/** A planned session from the API with the engine's session typed. */
export type PlanSession = Omit<PlannedSession, "session"> & { session: EngineSession };

interface PlanState {
  plan: (Omit<Plan, "sessions"> & { sessions: PlanSession[] }) | null;
  error: string | null;
  loading: boolean;
  /** The session an op is running on, or `"plan"` for a whole-plan op; null when nothing is in flight. */
  busy: string | null;
  /** What the last re-plan said it changed, for Today's banner until dismissed. */
  lastChanges: string[];
  showChanges: (messages: string[]) => void;
  dismissChanges: () => void;
  load: (opts?: { silent?: boolean }) => Promise<void>;
  /** The backend's answer when it applied the op; null when refused or failed. */
  run: (op: PlanOp) => Promise<Applied | null>;
  reset: () => void;
}

/** What the plan screen shows: last week (for sessions just done) through four weeks out. */
export function planRange(now: string = today()): { from: string; to: string } {
  const monday = mondayOf(now);
  return { from: addDays(monday, -7), to: addDays(monday, 27) };
}

const DONE: Record<PlanOp["kind"], string> = {
  move: "Moved.",
  swap: "Swapped.",
  undoSwap: "Swap undone.",
  anotherLikeThis: "Swapped for a workout like it.",
  ease: "Eased the next days.",
  makeLonger: "Made today's ride longer.",
  moveForReadiness: "Moved for your readiness.",
  skip: "Skipped.",
  break: "Paused your plan.",
  endBreak: "Back to your plan.",
  shape: "Your training is shaped.",
  replanFromRides: "Re-planned from your rides.",
  swapWorkout: "Swapped for your own workout.",
  schedule: "Added to your plan.",
  setVariant: "Switched.",
  restore: "Undone.",
  settings: "Re-planned with your settings.",
  limiter: "Re-planned around your limiter.",
};

const sessionOf = (op: PlanOp): string => ("sessionId" in op ? op.sessionId : "plan");

/** Change listeners (Today refreshes after any op), kept outside the store so stores don't import each other in a cycle. */
const changeListeners = new Set<() => void>();
export function onPlanChange(fn: () => void): () => void {
  changeListeners.add(fn);
  return () => changeListeners.delete(fn);
}

export const usePlan = create<PlanState>((set, get) => ({
  plan: null,
  error: null,
  loading: false,
  busy: null,
  lastChanges: [],
  showChanges: (messages) => {
    if (messages.length > 0) set({ lastChanges: messages });
  },
  dismissChanges: () => set({ lastChanges: [] }),
  load: async (opts = {}) => {
    if (!opts.silent) set({ loading: true, error: null });
    const { from, to } = planRange();
    try {
      const next = await api<PlanState["plan"] & object>(`/plan?from=${from}&to=${to}`);
      const before = get().plan?.revision;
      set({ plan: next, loading: false, error: null });
      if (opts.silent && before !== undefined && next.revision > before) {
        toast("Your plan changed on another device");
        for (const fn of changeListeners) fn();
      }
    } catch (err) {
      if (!opts.silent) set({ error: failureText(err), loading: false });
    }
  },
  run: async (op) => {
    if (get().busy) return null;
    set({ busy: sessionOf(op) });
    try {
      // Today can act before Plan has loaded: ask against the revision the backend has, not 0.
      if (!get().plan) await get().load({ silent: true });
      const result = await api<PlanOpResult>("/plan/ops", {
        method: "POST",
        body: { opId: crypto.randomUUID(), baseRevision: get().plan?.revision ?? 0, op },
      });
      if (op.kind === "anotherLikeThis") capture("session_shuffled", { found: result.applied });
      if (!result.applied) {
        toast(result.reason, "warning");
        return null;
      }
      toast(result.changed.length === 0 ? "Nothing needed to change." : DONE[op.kind], "success");
      get().showChanges(result.messages);
      // The answer is the whole plan; the screen reads its four weeks from the range again.
      await get().load({ silent: false });
      for (const fn of changeListeners) fn();
      return result;
    } catch (err) {
      toast(failureText(err), "danger");
      return null;
    } finally {
      set({ busy: null });
    }
  },
  reset: () => set({ plan: null, error: null, busy: null, lastChanges: [] }),
}));

/** A write that replanned outside the ops (a rating): its messages on Today, the plan and its readers refreshed. */
export async function afterReplan(messages: string[]): Promise<void> {
  usePlan.getState().showChanges(messages);
  if (usePlan.getState().plan) await usePlan.getState().load();
  for (const fn of changeListeners) fn();
}

export function findSession(plan: PlanState["plan"], id: string): PlanSession | undefined {
  return plan?.sessions.find((s) => s.id === id);
}
