import type { Changes } from "@zephyr/api";
import { useEffect } from "react";
import { api } from "../lib/api";
import { today } from "../lib/dates";
import { usePlan } from "./plan";
import { useProfile } from "./profile";
import { useStrength } from "./strength";
import { useAchievements, useActivities, useProgress, useToday } from "./views";
import { useWorkouts } from "./workouts";

const EVERY_MS = 4 * 60 * 1000;
/** The backend's page of changes; a full page means more waited, so everything loaded reloads. */
export const CHANGES_PAGE = 500;

let cursor: number | null = null;
let day = today();

export function resetChangesCursor(): void {
  cursor = null;
}

/** What a change of each kind makes stale, among the stores this tab has loaded. */
function reloadFor(kinds: Set<string>, all: boolean): void {
  const has = (...k: string[]) => all || k.some((x) => kinds.has(x));
  const silent = { silent: true };
  if (has("plan") && usePlan.getState().plan) void usePlan.getState().load(silent);
  if (has("plan", "activity", "checkin", "health", "profile", "progress") && useToday.getState().data) void useToday.getState().load(silent);
  if (has("plan", "activity", "profile", "progress") && useProgress.getState().data) void useProgress.getState().load(silent);
  if (has("activity", "progress") && useAchievements.getState().data) void useAchievements.getState().load(silent);
  if (has("activity") && useActivities.getState().data) void useActivities.getState().load(silent);
  if (has("profile") && useProfile.getState().profile) void useProfile.getState().load();
  if (has("activity", "profile") && useStrength.getState().data) void useStrength.getState().load();
  if (has("workout") && useWorkouts.getState().workouts) void useWorkouts.getState().load();
}

/**
 * Asks `/api/changes` after this tab's cursor and reloads only what those changes touch, as the apps refresh. The first
 * ask only takes the latest cursor: the screens just loaded everything. Today and Progress reload once the day turns.
 */
export async function refreshChanges(): Promise<void> {
  try {
    if (cursor === null) {
      cursor = (await api<Changes>("/changes")).cursor;
      return;
    }
    const answer = await api<Changes>(`/changes?since=${cursor}`);
    cursor = answer.cursor;
    const turned = today() !== day;
    day = today();
    if (answer.changes.length === 0 && !turned) return;
    reloadFor(new Set(answer.changes.map((c) => c.kind)), answer.changes.length >= CHANGES_PAGE || turned);
  } catch {
    // Offline or failing: the next refresh asks again from the same cursor.
  }
}

/** Returning to the tab, or every few minutes, refreshes what changed so another device's edits show. */
export function useLiveRefresh(signedIn: boolean): void {
  useEffect(() => {
    if (!signedIn) return;
    resetChangesCursor();
    void refreshChanges();
    const refresh = () => {
      if (document.visibilityState === "visible") void refreshChanges();
    };
    document.addEventListener("visibilitychange", refresh);
    const timer = setInterval(refresh, EVERY_MS);
    return () => {
      document.removeEventListener("visibilitychange", refresh);
      clearInterval(timer);
    };
  }, [signedIn]);
}
