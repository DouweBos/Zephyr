import { useEffect } from "react";
import { usePlan } from "./plan";
import { useToday } from "./views";

const EVERY_MS = 4 * 60 * 1000;

/** Returning to the tab, or every few minutes, refreshes the plan so another device's edits show. */
export function useLiveRefresh(signedIn: boolean): void {
  useEffect(() => {
    if (!signedIn) return;
    const refresh = () => {
      if (document.visibilityState !== "visible") return;
      if (usePlan.getState().plan) void usePlan.getState().load({ silent: true });
      if (useToday.getState().data) void useToday.getState().load({ silent: true });
    };
    document.addEventListener("visibilitychange", refresh);
    const timer = setInterval(refresh, EVERY_MS);
    return () => {
      document.removeEventListener("visibilitychange", refresh);
      clearInterval(timer);
    };
  }, [signedIn]);
}
