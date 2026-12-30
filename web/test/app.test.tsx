import { act, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { beforeEach, describe, expect, it } from "vitest";
import { App } from "../src/app/App";
import { useSession } from "../src/app/auth/session";
import { useProfile } from "../src/app/stores/profile";
import { useNetwork } from "../src/app/stores/network";
import { mockApi } from "./fetch";

const CONFIG = { clerkPublishableKey: "", providers: [] };
const CATALOG = { version: "1", workouts: [], exercises: [], strengthSessions: [] };

function at(path: string) {
  window.history.replaceState(null, "", path);
}

const start = useSession.getState().start;

beforeEach(() => {
  useSession.setState({ status: "loading", account: null, config: null, expired: false, start });
  useProfile.setState({ profile: null, error: null, loading: false });
  useNetwork.setState({ online: true });
});

describe("app shell", () => {
  it("shows a spinner, never a shell, while the account loads", () => {
    mockApi({});
    at("/app/today");
    useSession.setState({ start: async () => {} });
    render(<App />);
    expect(screen.getByLabelText("Loading")).toBeTruthy();
    expect(screen.queryByRole("navigation")).toBeNull();
  });

  it("lands signed out on Sample plans with the read-only shell, and sends a personal route to Sign in", async () => {
    mockApi({ "GET /api/config": CONFIG, "GET /api/catalog": CATALOG });
    at("/app/plan");
    render(<App />);
    await waitFor(() => expect(window.location.pathname).toBe("/app/sign-in"));
    expect(window.sessionStorage.getItem("zephyr.returnTo")).toBe("/plan");
    const nav = await screen.findByRole("navigation", { name: "Zephyr" });
    expect([...nav.querySelectorAll("a.nav-item")].map((a) => a.textContent)).toEqual(["Sample plans", "Library", "Sign in"]);
  });

  it("fills the window with onboarding for a rider who hasn't built a plan", async () => {
    window.localStorage.setItem("zephyr.devToken", "dev");
    mockApi({ "GET /api/config": CONFIG, "GET /api/catalog": CATALOG, "GET /api/profile": { fields: {} } });
    at("/app/plan");
    render(<App />);
    expect(await screen.findByRole("heading", { name: "Welcome to Zephyr" })).toBeTruthy();
    expect(screen.queryByRole("navigation", { name: "Zephyr" })).toBeNull();
  });

  it("keeps a deep link for an onboarded rider, with the full sidebar", async () => {
    window.localStorage.setItem("zephyr.devToken", "dev");
    const onboarded = { fields: { onboarded: { value: true, updatedAt: 1 } } };
    mockApi({ "GET /api/config": CONFIG, "GET /api/catalog": CATALOG, "GET /api/profile": onboarded });
    at("/app/settings");
    render(<App />);
    const nav = await screen.findByRole("navigation", { name: "Zephyr" });
    expect(nav.querySelectorAll("a.nav-item")).toHaveLength(8);
    expect(window.location.pathname).toBe("/app/settings");
  });

  it("says Zephyr can't be reached when the config doesn't load", async () => {
    mockApi({});
    at("/app/sample-plans");
    render(<App />);
    expect(await screen.findByText("Couldn't reach Zephyr")).toBeTruthy();
  });

  it("covers the screen when offline, leaving nothing behind it to edit", async () => {
    window.localStorage.setItem("zephyr.devToken", "dev");
    const onboarded = { fields: { onboarded: { value: true, updatedAt: 1 } } };
    mockApi({ "GET /api/config": CONFIG, "GET /api/catalog": CATALOG, "GET /api/profile": onboarded });
    at("/app/settings");
    render(<App />);
    const nav = await screen.findByRole("navigation", { name: "Zephyr" });
    act(() => useNetwork.getState().set(false));
    expect(screen.getByRole("alertdialog", { name: "You're offline" })).toBeTruthy();
    expect(nav.closest("[inert]")).not.toBeNull();
  });

  it("opens the sidebar's items with ⌘1 to ⌘8 or Ctrl", async () => {
    window.localStorage.setItem("zephyr.devToken", "dev");
    const onboarded = { fields: { onboarded: { value: true, updatedAt: 1 } } };
    mockApi({ "GET /api/config": CONFIG, "GET /api/catalog": CATALOG, "GET /api/profile": onboarded });
    at("/app/settings");
    render(<App />);
    await screen.findByRole("navigation", { name: "Zephyr" });
    fireEvent.keyDown(window, { key: "4", metaKey: true });
    expect(window.location.pathname).toBe("/app/library");
    fireEvent.keyDown(window, { key: "5", metaKey: true });
    expect(window.location.pathname).toBe("/app/ride");
    fireEvent.keyDown(window, { key: "8", ctrlKey: true });
    expect(window.location.pathname).toBe("/app/settings");
  });
});
