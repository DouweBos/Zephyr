import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { beforeEach, describe, expect, it } from "vitest";
import { Today } from "../src/app/screens/Today";
import { usePlan } from "../src/app/stores/plan";
import { useProfile } from "../src/app/stores/profile";
import { useToast } from "../src/app/stores/toast";
import { useToday } from "../src/app/stores/views";
import { mockApi } from "./fetch";
import { todayView, useFixtureCatalog } from "./fixtures";

beforeEach(() => {
  useFixtureCatalog();
  useToday.setState({ data: null, error: null, loading: false });
  usePlan.setState({ plan: { revision: 3, engineVersion: "0.1.0", weeks: [], plan: null, sessions: [], actions: {} }, busy: null });
  useProfile.setState({ profile: { fields: {}, profile: {}, onboarded: false } });
  useToast.setState({ toast: null });
});

describe("Today", () => {
  it("shows skeletons until the backend answers, then the week line, today's session and Ride it", async () => {
    mockApi({ "GET /api/today": todayView() });
    render(<Today />);
    expect(screen.getAllByLabelText("Loading").length).toBeGreaterThan(0);
    expect(await screen.findByText("VO2max 5×4")).toBeTruthy();
    expect(screen.getByText("Build week 2 of 4")).toBeTruthy();
    expect(screen.getByRole("link", { name: "Ride it" }).getAttribute("href")).toBe("/app/ride?session=s1");
    expect(screen.queryByRole("button", { name: /start/i })).toBeNull();
  });

  it("gives way to Couldn't reach Zephyr with Try again when the backend fails", async () => {
    mockApi({ "GET /api/today": new Response("{}", { status: 503 }) });
    render(<Today />);
    expect(await screen.findByText("Couldn't reach Zephyr")).toBeTruthy();
    expect(screen.getByRole("button", { name: /Try again/ })).toBeTruthy();
  });

  it("sends Another workout like this as one op and shows the planner's refusal, keeping the plan", async () => {
    const calls = mockApi({
      "GET /api/today": todayView(),
      "POST /api/plan/ops": { applied: false, reason: "There's no other workout like this one for that day." },
    });
    render(<Today />);
    fireEvent.click(await screen.findByRole("button", { name: /Another workout like this/ }));
    await waitFor(() => expect(useToast.getState().toast?.text).toBe("There's no other workout like this one for that day."));
    const op = calls.find((c) => c.method === "POST")!;
    expect(op.body).toMatchObject({ baseRevision: 3, op: { kind: "anotherLikeThis", sessionId: "s1" } });
    expect(usePlan.getState().plan?.revision).toBe(3);
  });

  it("asks for the plan's revision before an op when Plan hasn't loaded, rather than sending 0", async () => {
    usePlan.setState({ plan: null });
    const calls = mockApi({
      "GET /api/today": todayView(),
      "GET /api/plan": { revision: 7, engineVersion: "0.1.0", weeks: [], plan: null, sessions: [], actions: {} },
      "POST /api/plan/ops": { applied: false, reason: "No." },
    });
    render(<Today />);
    fireEvent.click(await screen.findByRole("button", { name: /Another workout like this/ }));
    await waitFor(() => expect(calls.some((c) => c.method === "POST")).toBe(true));
    expect(calls.find((c) => c.method === "POST")!.body).toMatchObject({ baseRevision: 7 });
  });

  it("offers Move it under a low-readiness session, and posts the check-in", async () => {
    const calls = mockApi({
      "GET /api/today": todayView({ advice: { move: { sessionId: "s1", day: "2027-01-07", message: "Readiness is low today. Move VO2max 5×4 to Thursday?" }, addedLoad: null } }),
      "POST /api/checkins": { ok: true, changed: [] },
    });
    render(<Today />);
    expect(await screen.findByRole("button", { name: "Move it" })).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "Tired" }));
    await waitFor(() => expect(calls.some((c) => c.path === "/api/checkins")).toBe(true));
    expect(calls.find((c) => c.path === "/api/checkins")!.body).toMatchObject({ answers: { feeling: 2 } });
  });

  it("replaces the check-in with the paused state during a break", async () => {
    mockApi({ "GET /api/today": todayView() });
    useProfile.setState({ profile: { fields: { breaks: { value: [{ reason: "sick", start: new Date().toISOString() }], updatedAt: 1 } }, profile: {}, onboarded: false } });
    render(<Today />);
    expect(await screen.findByText("Plan paused: you're sick")).toBeTruthy();
    expect(screen.getByRole("button", { name: "I can train today" })).toBeTruthy();
    expect(screen.queryByText("How do you feel?")).toBeNull();
  });
});
