import { beforeEach, describe, expect, it } from "vitest";
import { usePlan } from "../src/app/stores/plan";
import { useProfile } from "../src/app/stores/profile";
import { refreshChanges, resetChangesCursor } from "../src/app/stores/refresh";
import { useToast } from "../src/app/stores/toast";
import { useActivities, useToday } from "../src/app/stores/views";
import { useWorkouts } from "../src/app/stores/workouts";
import { mockApi } from "./fetch";
import { todayView } from "./fixtures";

const plan = (revision: number) => ({ revision, engineVersion: "0.1.0", weeks: [], plan: null, sessions: [], actions: {} });

beforeEach(() => {
  resetChangesCursor();
  usePlan.setState({ plan: plan(4), busy: null });
  useToday.setState({ data: todayView(), error: null, loading: false });
  useActivities.setState({ data: { activities: [] }, error: null, loading: false });
  useProfile.setState({ profile: { fields: {}, profile: {}, onboarded: true } });
  useWorkouts.setState({ workouts: [] });
  useToast.setState({ toast: null });
});

describe("the changes cursor", () => {
  it("takes the latest cursor first, then reloads only what changed after it", async () => {
    let changes: { seq: number; kind: string; id: string; at: number }[] = [];
    const calls = mockApi({
      "GET /api/changes": () => ({ changes, cursor: changes.at(-1)?.seq ?? 41 }),
      "GET /api/plan": plan(5),
      "GET /api/today": todayView(),
      "GET /api/activities": { activities: [] },
    });
    await refreshChanges();
    expect(calls.map((c) => c.path)).toEqual(["/api/changes"]);

    await refreshChanges();
    expect(calls.map((c) => c.path)).toEqual(["/api/changes", "/api/changes?since=41"]);

    changes = [{ seq: 42, kind: "activity", id: "strava-1", at: 1 }, { seq: 43, kind: "plan", id: "plan", at: 1 }];
    calls.length = 0;
    await refreshChanges();
    await new Promise((r) => setTimeout(r, 0));
    const paths = calls.map((c) => c.path.split("?")[0]);
    expect(calls[0]!.path).toBe("/api/changes?since=41");
    expect(paths).toContain("/api/plan");
    expect(paths).toContain("/api/today");
    expect(paths).toContain("/api/activities");
    expect(paths).not.toContain("/api/workouts");
    expect(useToast.getState().toast?.text).toBe("Your plan changed on another device");

    changes = [];
    calls.length = 0;
    await refreshChanges();
    expect(calls.map((c) => c.path)).toEqual(["/api/changes?since=43"]);
  });
});
