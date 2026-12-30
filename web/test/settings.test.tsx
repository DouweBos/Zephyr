import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { useSession } from "../src/app/auth/session";
import { Connections } from "../src/app/screens/Connections";
import { Settings } from "../src/app/screens/Settings";
import { takeOAuthResult, useConnections } from "../src/app/stores/connections";
import { useToast } from "../src/app/stores/toast";
import { usePlan } from "../src/app/stores/plan";
import { useProfile } from "../src/app/stores/profile";
import { mockApi } from "./fetch";

const config = {
  clerkPublishableKey: "",
  providers: [
    { id: "strava", name: "Strava", capabilities: ["activities"], configured: false },
    { id: "intervals", name: "intervals.icu", capabilities: ["activities"], configured: true },
  ],
};

beforeEach(() => {
  useSession.setState({ status: "signedIn", account: { name: "Sam Rider", email: "sam@example.com" }, config });
  useProfile.setState({ profile: { fields: { weightKg: { value: 70, updatedAt: 1 }, focus: { value: "climbing", updatedAt: 1 } }, profile: {}, onboarded: false } });
  usePlan.setState({ plan: { revision: 2, engineVersion: "0.1.0", weeks: [], plan: null, sessions: [] }, busy: null });
});

describe("Settings", () => {
  it("saves only changed fields, stamped, and re-plans after a training change", async () => {
    const calls = mockApi({
      "PATCH /api/profile": (body: { fields: Record<string, { value: unknown }> }) => ({ fields: Object.fromEntries(Object.entries(body.fields).map(([k, v]) => [k, { value: v.value, updatedAt: 2 }])) }),
      "POST /api/plan/ops": { applied: true, plan: { revision: 3, engineVersion: "0.1.0", weeks: [], sessions: [] }, changed: [], messages: [], warnings: [] },
      "GET /api/plan": { revision: 3, engineVersion: "0.1.0", weeks: [], sessions: [] },
    });
    render(<Settings />);
    expect(screen.getByText("Sam Rider")).toBeTruthy();
    fireEvent.change(screen.getByLabelText("Hours a week"), { target: { value: "10" } });
    fireEvent.click(screen.getByRole("button", { name: "Save changes" }));
    await waitFor(() => expect(calls.some((c) => c.path === "/api/plan/ops")).toBe(true));
    const patch = calls.find((c) => c.method === "PATCH")!.body as { fields: Record<string, { value: unknown; updatedAt: number }> };
    expect(Object.keys(patch.fields)).toEqual(["weeklyHours"]);
    expect(patch.fields.weeklyHours!.value).toBe(10);
    expect(calls.find((c) => c.path === "/api/plan/ops")!.body).toMatchObject({ op: { kind: "replanFromRides" } });
  });

  it("keeps the appearance in this browser and says Health comes from the iPhone", () => {
    mockApi({});
    render(<Settings />);
    fireEvent.click(screen.getByRole("button", { name: "Dark" }));
    expect(document.documentElement.dataset.appearance).toBe("dark");
    expect(window.localStorage.getItem("zephyr.appearance")).toBe("dark");
    expect(screen.getByText(/Readiness uses Health from your iPhone/)).toBeTruthy();
  });
});

describe("Connections", () => {
  it("shows a provider without a registered app as unavailable, not broken, and offers Connect for one that has", async () => {
    mockApi({
      "GET /api/providers": [
        { id: "strava", connected: false, athleteName: null, connectedAt: null },
        { id: "intervals", connected: false, athleteName: null, connectedAt: null },
      ],
    });
    render(<Connections />);
    const strava = await screen.findByRole("region", { name: "Strava" });
    expect(strava.textContent).toContain("Not available yet");
    expect(screen.getByRole("region", { name: "intervals.icu" }).querySelector("button")?.textContent).toContain("Connect");
  });
});

describe("Connections OAuth", () => {
  it("starts Connect as a web sign-in and toasts the callback's result on return, clearing it from the URL", async () => {
    window.history.replaceState(null, "", "/app/connections?status=connected&provider=intervals");
    const calls = mockApi({
      "GET /api/providers": [
        { id: "strava", connected: false, athleteName: null, connectedAt: null },
        { id: "intervals", connected: true, athleteName: "Sam", connectedAt: 1 },
      ],
      "POST /api/providers/intervals/authorize": { url: "https://intervals.icu/oauth/authorize?state=s" },
    });
    render(<Connections />);
    await screen.findByText(/Connected as Sam/);
    expect(useToast.getState().toast?.text).toBe("Connected to intervals.icu.");
    expect(window.location.search).toBe("");

    window.history.replaceState(null, "", "/app/connections?status=error&provider=strava&reason=access_denied");
    takeOAuthResult(() => "Strava");
    expect(useToast.getState().toast).toMatchObject({ text: "You didn't allow Zephyr access.", tone: "danger" });

    await useConnections.getState().connect("intervals").catch(() => {});
    expect(calls.find((c) => c.path === "/api/providers/intervals/authorize")?.body).toEqual({ client: "web" });
  });
});
