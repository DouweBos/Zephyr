import { cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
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
  usePlan.setState({ plan: { revision: 2, engineVersion: "0.1.0", weeks: [], plan: null, sessions: [], actions: {} }, busy: null });
});

describe("Settings", () => {
  const replanned = {
    "PATCH /api/profile": (body: { fields: Record<string, { value: unknown }> }) => ({ fields: Object.fromEntries(Object.entries(body.fields).map(([k, v]) => [k, { value: v.value, updatedAt: 2 }])) }),
    "POST /api/plan/ops": { applied: true, plan: { revision: 3, engineVersion: "0.1.0", weeks: [], sessions: [], actions: {} }, changed: [], messages: [], warnings: [] },
    "GET /api/plan": { revision: 3, engineVersion: "0.1.0", weeks: [], sessions: [], actions: {} },
    "GET /api/profile": { fields: {}, profile: {}, onboarded: true },
  };

  it("sends training changes to the planner as the settings op, and the rest as stamped profile fields", async () => {
    const calls = mockApi(replanned);
    render(<Settings />);
    expect(screen.getByText("Sam Rider")).toBeTruthy();
    fireEvent.change(screen.getByLabelText("Hours a week"), { target: { value: "10" } });
    fireEvent.change(screen.getByLabelText("Weight"), { target: { value: "68" } });
    fireEvent.click(screen.getByRole("button", { name: "Save changes" }));
    await waitFor(() => expect(calls.some((c) => c.path === "/api/plan/ops")).toBe(true));
    const patch = calls.find((c) => c.method === "PATCH")!.body as { fields: Record<string, { value: unknown; updatedAt: number }> };
    expect(Object.keys(patch.fields)).toEqual(["weightKg"]);
    expect(calls.find((c) => c.path === "/api/plan/ops")!.body).toMatchObject({ op: { kind: "settings", fields: { weeklyHours: 10 } } });
  });

  it("makes strength a clear choice: off sends 0 a week and hides its rows, on again restores the count and asks where", async () => {
    const calls = mockApi(replanned);
    useProfile.setState({ profile: { fields: { strengthPerWeek: { value: 1, updatedAt: 1 }, equipment: { value: "gym", updatedAt: 1 } }, profile: {}, onboarded: true } });
    render(<Settings />);
    const toggle = screen.getByRole("switch", { name: /Strength training/ });
    expect((toggle as HTMLInputElement).checked).toBe(true);
    expect(screen.getByRole("group", { name: "Sessions a week" }).textContent).toBe("12");
    expect(screen.getByRole("group", { name: "Where" }).textContent).toBe("GymHomeBodyweight");
    fireEvent.click(toggle);
    expect(screen.queryByRole("group", { name: "Sessions a week" })).toBeNull();
    expect(screen.queryByRole("group", { name: "Where" })).toBeNull();
    expect(screen.getByText(/Off: Zephyr plans and offers rides only/)).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "Save changes" }));
    await waitFor(() => expect(calls.some((c) => c.path === "/api/plan/ops")).toBe(true));
    expect(calls.find((c) => c.path === "/api/plan/ops")!.body).toMatchObject({ op: { kind: "settings", fields: { strengthPerWeek: 0 } } });
    expect(calls.some((c) => c.method === "PATCH")).toBe(false);
    cleanup();
    useProfile.setState({ profile: { fields: { strengthPerWeek: { value: 1, updatedAt: 1 } }, profile: {}, onboarded: true } });
    render(<Settings />);
    const again = screen.getByRole("switch", { name: /Strength training/ });
    fireEvent.click(again);
    fireEvent.click(again);
    expect(screen.getByRole("button", { name: "1", pressed: true })).toBeTruthy();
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

describe("Training area", () => {
  it("finds a place by name through the backend and keeps it as the training area, rounded", async () => {
    const calls = mockApi({
      "GET /api/places": { places: [{ name: "Utrecht", region: "Utrecht", country: "Netherlands", latitude: 52.1, longitude: 5.1 }] },
      "PATCH /api/profile": (body: { fields: Record<string, { value: unknown }> }) => ({ fields: { trainingArea: { value: body.fields.trainingArea!.value, updatedAt: 2 } }, profile: {}, onboarded: true }),
    });
    render(<Settings />);
    expect(screen.getByText(/Not set: Today shows no weather swaps/)).toBeTruthy();
    fireEvent.change(screen.getByRole("searchbox", { name: "Search for a town or city" }), { target: { value: "Utrecht" } });
    fireEvent.click(screen.getByRole("button", { name: "Search" }));
    fireEvent.click(await screen.findByRole("button", { name: "Utrecht, Netherlands" }));
    await waitFor(() => expect(useToast.getState().toast?.text).toBe("Weather swaps now follow Utrecht."));
    expect(calls.find((c) => c.method === "GET")!.path).toBe("/api/places?q=Utrecht");
    expect((calls.find((c) => c.method === "PATCH")!.body as { fields: Record<string, { value: unknown }> }).fields.trainingArea!.value).toEqual({
      latitude: 52.1,
      longitude: 5.1,
      name: "Utrecht",
    });
    expect(screen.getByText("Utrecht")).toBeTruthy();
  });

  it("offers this browser's location, rounded to about 10 km before it leaves", async () => {
    const calls = mockApi({ "PATCH /api/profile": (body: { fields: Record<string, { value: unknown }> }) => ({ fields: { trainingArea: { value: body.fields.trainingArea!.value, updatedAt: 2 } }, profile: {}, onboarded: true }) });
    Object.defineProperty(navigator, "geolocation", {
      configurable: true,
      value: { getCurrentPosition: (ok: (p: { coords: { latitude: number; longitude: number } }) => void) => ok({ coords: { latitude: 50.51861, longitude: 5.24012 } }) },
    });
    render(<Settings />);
    fireEvent.click(screen.getByRole("button", { name: "Use my location" }));
    await waitFor(() => expect(calls.some((c) => c.method === "PATCH")).toBe(true));
    expect((calls[0]!.body as { fields: Record<string, { value: unknown }> }).fields.trainingArea!.value).toEqual({ latitude: 50.5, longitude: 5.2 });
    expect(await screen.findByText("Around 50.5, 5.2")).toBeTruthy();
    Reflect.deleteProperty(navigator, "geolocation");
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
