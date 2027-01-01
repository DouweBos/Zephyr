import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { addDays, mondayOf, today } from "../src/app/lib/dates";
import { Plan } from "../src/app/screens/Plan";
import { SessionDetail } from "../src/app/screens/SessionDetail";
import { useSession } from "../src/app/auth/session";
import { useConnections } from "../src/app/stores/connections";
import { usePlan } from "../src/app/stores/plan";
import { useProfile } from "../src/app/stores/profile";
import { useToast } from "../src/app/stores/toast";
import { useToday } from "../src/app/stores/views";
import { mockApi } from "./fetch";
import { session, todayView, useFixtureCatalog } from "./fixtures";

const monday = mondayOf(today());
const tomorrow = addDays(today(), 1);
const sunday = addDays(monday, 6);
const weeks = [0, 7, 14, 21].map((d, i) => ({ start: addDays(monday, d), phase: i === 3 ? "recovery" : "base", cycle: 1, weekInCycle: i + 1, targetTSS: 300 }));
const plan = (revision: number, day = today()) => ({
  revision,
  engineVersion: "0.1.0",
  weeks,
  plan: null,
  sessions: [{ id: "s1", date: day, session: session("s1", "end-60") }],
  actions: {
    s1: {
      moveTo: tomorrow <= sunday ? [{ day: tomorrow, allowed: true }, { day: sunday, allowed: false, reason: "No time on Sunday." }] : [],
      rideIndoors: { allowed: false, reason: "It's already an indoor ride." },
      anotherLikeThis: { allowed: true },
      strength: null,
    },
  },
});

beforeEach(() => {
  useFixtureCatalog();
  usePlan.setState({ plan: null, error: null, busy: null, loading: false });
  useProfile.setState({ profile: { fields: {}, profile: {}, onboarded: false } });
  useToday.setState({ data: todayView(), error: null, loading: false });
  useToast.setState({ toast: null });
});

describe("Plan", () => {
  it("shows the backend's four weeks with their phases, and today's session linking its detail", async () => {
    mockApi({ "GET /api/plan": plan(4) });
    render(<Plan />);
    expect(await screen.findByRole("region", { name: "This week" })).toBeTruthy();
    expect(screen.getAllByRole("region", { name: /week/i })).toHaveLength(4);
    expect(screen.getByText("Recovery · week 4 of 4")).toBeTruthy();
    expect(screen.getByText("Endurance 60").closest("a")?.getAttribute("href")).toBe("/app/sessions/s1");
  });

  it("offers Move to with only the days the plan's actions allow, so dragging is never the only way", async () => {
    if (tomorrow >= sunday) return; // Saturday or Sunday: no allowed day besides the refused one.
    mockApi({ "GET /api/plan": plan(4) });
    render(<Plan />);
    fireEvent.click(await screen.findByRole("button", { name: "Actions for Endurance 60" }));
    const items = within(screen.getByRole("menu")).getAllByRole("menuitem").map((i) => i.textContent);
    expect(items.filter((t) => t !== "Another workout like this" && t !== "Skip")).toHaveLength(1);
  });

  it("sends a move as one op and then shows the plan the backend answers, never a local guess", async () => {
    const target = tomorrow <= sunday ? tomorrow : undefined;
    if (!target) return; // Sunday: no day left to move to.
    let revision = 4;
    const calls = mockApi({
      "GET /api/plan": () => plan(revision, revision === 5 ? target : today()),
      "POST /api/plan/ops": () => {
        revision = 5;
        return { applied: true, plan: plan(5, target), changed: ["s1"], messages: ["Endurance 60 moved."], warnings: [] };
      },
    });
    render(<Plan />);
    fireEvent.click(await screen.findByRole("button", { name: "Actions for Endurance 60" }));
    const menu = screen.getByRole("menu");
    fireEvent.click(within(menu).getAllByRole("menuitem")[0]!);
    await waitFor(() => expect(usePlan.getState().plan?.revision).toBe(5));
    expect(calls.find((c) => c.method === "POST")!.body).toMatchObject({ baseRevision: 4, op: { kind: "move", sessionId: "s1", to: target } });
    expect(useToast.getState().toast?.text).toBe("Moved.");
    expect(usePlan.getState().lastChanges).toEqual(["Endurance 60 moved."]);
  });

  it("says No plan yet with Build my plan when there are no weeks", async () => {
    mockApi({ "GET /api/plan": { revision: 0, engineVersion: null, weeks: [], sessions: [], actions: {} } });
    render(<Plan />);
    expect(await screen.findByText("No plan yet")).toBeTruthy();
    expect(screen.getByRole("button", { name: "Build my plan" })).toBeTruthy();
  });
});

describe("Session detail", () => {
  it("sends a planned ride to each connected service that takes workouts, built by the backend", async () => {
    window.history.replaceState(null, "", "/app/sessions/s1");
    useSession.setState({
      config: {
        clerkPublishableKey: "",
        providers: [
          { id: "garmin", name: "Garmin", capabilities: ["activities", "workouts"], configured: true },
          { id: "strava", name: "Strava", capabilities: ["activities"], configured: true },
        ],
      },
    });
    useConnections.setState({ links: null, busy: null });
    const calls = mockApi({
      "GET /api/plan": plan(4),
      "GET /api/providers": [
        { id: "garmin", connected: true, athleteName: null, connectedAt: 1 },
        { id: "strava", connected: true, athleteName: null, connectedAt: 1 },
      ],
      "POST /api/plan/send": { deliveries: [{ provider: "garmin", sent: 1, failed: false, results: [] }] },
    });
    render(<SessionDetail />);
    fireEvent.click(await screen.findByRole("button", { name: "Send to Garmin" }));
    expect(screen.queryByRole("button", { name: "Send to Strava" })).toBeNull();
    await waitFor(() => expect(useToast.getState().toast?.text).toBe("Sent to Garmin."));
    expect(calls.find((c) => c.path === "/api/plan/send")!.body).toEqual({ provider: "garmin", sessionIds: ["s1"] });
  });

  it("shows a ride's profile and steps in watts, Share as .zwo, and Ride it", async () => {
    window.history.replaceState(null, "", "/app/sessions/s1");
    const calls = mockApi({ "GET /api/plan": plan(4), "GET /api/workouts/end-60/zwo": { name: "Custom-Endurance-60.zwo", sessionId: null, xml: "<workout_file/>" } });
    render(<SessionDetail />);
    expect(await screen.findByRole("heading", { name: "Endurance 60" })).toBeTruthy();
    expect(screen.getByRole("img", { name: /Workout profile/ })).toBeTruthy();
    expect(screen.getAllByText("163 W").length).toBeGreaterThan(0);
    expect(screen.queryByRole("button", { name: /start|ride now/i })).toBeNull();
    expect(screen.getByRole("link", { name: "Ride it" }).getAttribute("href")).toBe("/app/ride?session=s1");
    const saved: string[] = [];
    URL.createObjectURL = () => "blob:zwo";
    URL.revokeObjectURL = () => {};
    const click = vi.spyOn(HTMLAnchorElement.prototype, "click").mockImplementation(function (this: HTMLAnchorElement) {
      saved.push(this.download);
    });
    fireEvent.click(screen.getByRole("button", { name: /Share as .zwo/ }));
    // The backend writes the file at the rider's FTP.
    await waitFor(() => expect(saved).toEqual(["Endurance-60.zwo"]));
    expect(calls.some((c) => c.path === "/api/workouts/end-60/zwo")).toBe(true);
    click.mockRestore();
  });

  it("shows a done session's ride and How it went from the backend's review", async () => {
    window.history.replaceState(null, "", "/app/sessions/s1");
    const done = { ...plan(4), sessions: [{ id: "s1", date: today(), session: session("s1", "end-60", { status: "completed", activityID: "z-1" }) }] };
    mockApi({
      "GET /api/plan": done,
      "GET /api/activities/z-1": {
        id: "z-1",
        source: "zephyr",
        name: "Endurance 60",
        sport: "virtualRide",
        startDate: today(),
        durationSec: 3600,
        laps: [],
        tss: 55,
        review: { sessionId: "s1", verdict: "asPlanned", compliance: { intervals: [], plannedTSS: 58, actualTSS: 55, loadRatio: 0.95, timeInZone: { "2": 3000 } } },
      },
    });
    render(<SessionDetail />);
    const card = await screen.findByRole("region", { name: "How it went" });
    expect(card.textContent).toContain("The week carries on as planned.");
    expect(within(card).getByText("58")).toBeTruthy();
    expect(screen.getByRole("link", { name: /View the activity/ }).getAttribute("href")).toBe("/app/activities/z-1");
  });

  it("shows a planned strength session's exercises for the rider's equipment: name, cue, sets, reps and rest", async () => {
    window.history.replaceState(null, "", "/app/sessions/s2");
    const strength = { ...plan(4), sessions: [{ id: "s2", date: today(), session: session("s2", "str-a", { kind: { strength: { templateID: "str-a" } } }) }] };
    mockApi({ "GET /api/plan": strength });
    useProfile.setState({ profile: { fields: { equipment: { value: "none", updatedAt: 1 } }, profile: {}, onboarded: true } });
    render(<SessionDetail />);
    expect(await screen.findByRole("heading", { name: "Exercises · Bodyweight" })).toBeTruthy();
    expect(screen.getByText("Tempo Squat")).toBeTruthy();
    expect(screen.getByText("Three seconds down.")).toBeTruthy();
    expect(screen.getByText(/4 × 6/)).toBeTruthy();
    expect(screen.getByText("150 s rest")).toBeTruthy();
  });

  it("says Session not found when the plan no longer has it", async () => {
    window.history.replaceState(null, "", "/app/sessions/gone");
    mockApi({ "GET /api/plan": plan(4) });
    render(<SessionDetail />);
    expect(await screen.findByText("Session not found")).toBeTruthy();
  });
});
