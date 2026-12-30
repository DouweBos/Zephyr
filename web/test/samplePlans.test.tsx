import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { beforeEach, describe, expect, it } from "vitest";
import { useSession } from "../src/app/auth/session";
import { SamplePlanDetail } from "../src/app/screens/SamplePlans";
import { useProfile } from "../src/app/stores/profile";
import { useSamplePlans } from "../src/app/stores/views";
import { mockApi } from "./fetch";
import { at, session, useFixtureCatalog } from "./fixtures";

const plans = (hours: number) => ({
  hours,
  plans: [
    {
      focus: "climbing",
      plan: { id: "p", anchor: at(0), updatedAt: at(0), weeks: [{ start: at(0), phase: "base", cycle: 1, weekInCycle: 1, targetTSS: 320, sessions: [session("x1", "end-60")] }] },
    },
  ],
});

beforeEach(() => {
  useFixtureCatalog();
  useSamplePlans.setState({ data: null, error: null, loading: false, hours: 8 });
  useProfile.setState({ profile: null });
  window.history.replaceState(null, "", "/app/sample-plans/climbing");
});

describe("Sample plans", () => {
  it("shows the cycle for the hours picked, asking the backend again when they change", async () => {
    useSession.setState({ status: "signedOut" });
    const calls = mockApi({ "GET /api/sample-plans": () => plans(8) });
    render(<SamplePlanDetail />);
    expect(await screen.findByText("Base week 1 of 4")).toBeTruthy();
    expect(screen.getByText("Endurance 60")).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "12 hours" }));
    await waitFor(() => expect(calls.some((c) => c.path.startsWith("/api/sample-plans?hours=12"))).toBe(true));
  });

  it("signs in before starting a plan, then returns to onboarding with its focus and hours", async () => {
    useSession.setState({ status: "signedOut" });
    mockApi({ "GET /api/sample-plans": plans(8) });
    render(<SamplePlanDetail />);
    fireEvent.click(await screen.findByRole("button", { name: "Start this plan" }));
    expect(window.location.pathname).toBe("/app/sign-in");
    expect(window.sessionStorage.getItem("zephyr.returnTo")).toBe("/onboarding?focus=climbing&hours=8");
  });
});
