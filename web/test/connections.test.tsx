import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { beforeEach, describe, expect, it } from "vitest";
import { useSession } from "../src/app/auth/session";
import { Connections } from "../src/app/screens/Connections";
import { useConnections } from "../src/app/stores/connections";
import { usePlan } from "../src/app/stores/plan";
import { useToast } from "../src/app/stores/toast";
import { mockApi } from "./fetch";

const config = {
  clerkPublishableKey: "",
  providers: [
    { id: "strava", name: "Strava", capabilities: ["activities", "webhooks", "uploads"], configured: true },
    { id: "garmin", name: "Garmin", capabilities: ["activities", "workouts", "webhooks"], configured: true },
    { id: "intervals", name: "intervals.icu", capabilities: ["activities", "workouts", "uploads", "calendar"], configured: true },
  ],
};

const links = (connected: string[]) =>
  config.providers.map((p) => ({ id: p.id, connected: connected.includes(p.id), athleteName: connected.includes(p.id) ? "Sam" : null, connectedAt: 1 }));

const emptyPlan = { revision: 3, engineVersion: "0.1.0", weeks: [], plan: null, sessions: [] };

beforeEach(() => {
  useSession.setState({ status: "signedIn", account: { name: "Sam Rider", email: null }, config });
  useConnections.setState({ links: null, busy: null, calendars: [], pastRidesOffer: null, lastImport: null });
  usePlan.setState({ plan: emptyPlan, busy: null, lastChanges: [] });
  useToast.setState({ toast: null });
});

describe("Send the next 7 days", () => {
  it("asks the backend to build and send the coming week, and says what each service took", async () => {
    const calls = mockApi({
      "GET /api/providers": links(["garmin", "intervals"]),
      "POST /api/plan/send": { deliveries: [{ provider: "garmin", sent: 4, failed: false, results: [] }] },
    });
    render(<Connections />);
    fireEvent.click(await screen.findByRole("button", { name: "Send the next 7 days" }));
    await waitFor(() => expect(useToast.getState().toast?.text).toBe("Sent 4 workouts to Garmin."));
    expect(calls.find((c) => c.path === "/api/plan/send")!.body).toEqual({});
    // intervals.icu's calendar follows its own toggle: off, nothing goes there.
    expect(calls.some((c) => c.path.startsWith("/api/plan/calendar"))).toBe(false);
  });

  it("is off until a service that takes workouts is connected", async () => {
    mockApi({ "GET /api/providers": links(["strava"]) });
    render(<Connections />);
    expect((await screen.findByRole("button", { name: "Send the next 7 days" })).hasAttribute("disabled")).toBe(true);
    expect(screen.getByRole("button", { name: "Import rides" }).hasAttribute("disabled")).toBe(false);
  });
});

describe("intervals.icu's calendar", () => {
  it("puts the coming week on the calendar when turned on, keeps it in step after a plan change here, and takes it off", async () => {
    const calls = mockApi({
      "GET /api/providers": links(["intervals"]),
      "PUT /api/plan/calendar/intervals": (body: { on: boolean }) => ({ sent: body.on ? 3 : 0, removed: body.on ? 0 : 3 }),
      "POST /api/plan/ops": { applied: true, plan: emptyPlan, changed: ["s1"], messages: [], warnings: [] },
      "GET /api/plan": emptyPlan,
    });
    render(<Connections />);
    const toggle = await screen.findByRole("switch", { name: /Keep my plan on the intervals.icu calendar/ });
    expect((toggle as HTMLInputElement).checked).toBe(false);
    fireEvent.click(toggle);
    await waitFor(() => expect(useToast.getState().toast?.text).toBe("Put 3 workouts on intervals.icu."));
    expect(calls.find((c) => c.path === "/api/plan/calendar/intervals")!.body).toEqual({ on: true });
    expect(JSON.parse(localStorage.getItem("zephyr.calendarProviders")!)).toEqual(["intervals"]);

    await usePlan.getState().run({ kind: "ease" });
    await waitFor(() => expect(calls.filter((c) => c.path === "/api/plan/calendar/intervals")).toHaveLength(2));

    fireEvent.click(screen.getByRole("switch", { name: /Keep my plan on the intervals.icu calendar/ }));
    await waitFor(() => expect(useToast.getState().toast?.text).toBe("Took Zephyr's workouts off intervals.icu."));
    expect(calls.at(-1)!.body).toEqual({ on: false });
    expect(useConnections.getState().calendars).toEqual([]);
  });

  it("offers the last 90 days of rides once on first connecting, and Upload rides sends them from the backend", async () => {
    window.history.replaceState(null, "", "/app/connections?status=connected&provider=intervals");
    const calls = mockApi({
      "GET /api/providers": links(["intervals"]),
      "POST /api/providers/intervals/backfill": { rides: 6, sent: 5, already: 1, rejected: 0, failed: 0 },
    });
    render(<Connections />);
    const offer = await screen.findByRole("region", { name: "Upload past rides" });
    expect(offer.textContent).toContain("last 90 days");
    fireEvent.click(screen.getByRole("button", { name: "Upload rides" }));
    await waitFor(() => expect(useToast.getState().toast?.text).toBe("Sent 6 rides from the last 90 days to intervals.icu."));
    expect(calls.find((c) => c.path === "/api/providers/intervals/backfill")!.body).toEqual({ days: 90 });
    expect(screen.queryByRole("region", { name: "Upload past rides" })).toBeNull();

    // Not offered again on the next connect.
    window.history.replaceState(null, "", "/app/connections?status=connected&provider=intervals");
    const { takeOAuthResult } = await import("../src/app/stores/connections");
    takeOAuthResult();
    expect(useConnections.getState().pastRidesOffer).toBeNull();
  });

  it("sends nothing on Not now", async () => {
    window.history.replaceState(null, "", "/app/connections?status=connected&provider=intervals");
    const calls = mockApi({ "GET /api/providers": links(["intervals"]) });
    render(<Connections />);
    fireEvent.click(await screen.findByRole("button", { name: "Not now" }));
    expect(screen.queryByRole("region", { name: "Upload past rides" })).toBeNull();
    expect(calls.some((c) => c.path.includes("backfill"))).toBe(false);
  });
});

describe("Import rides", () => {
  it("pulls each connected service's rides through the backend and shows what the replan changed on Today", async () => {
    const calls = mockApi({
      "GET /api/providers": links(["strava", "garmin"]),
      "POST /api/providers/strava/import": { changed: ["s1"], messages: ["Eased Thursday after Tuesday's long ride."], added: 2 },
      "POST /api/providers/garmin/import": { changed: [], messages: [], added: 1 },
      "GET /api/plan": emptyPlan,
    });
    render(<Connections />);
    fireEvent.click(await screen.findByRole("button", { name: "Import rides" }));
    await waitFor(() => expect(useToast.getState().toast?.text).toBe("Imported 3 rides."));
    expect(calls.filter((c) => c.path.endsWith("/import")).map((c) => c.path)).toEqual(["/api/providers/strava/import", "/api/providers/garmin/import"]);
    expect(usePlan.getState().lastChanges).toEqual(["Eased Thursday after Tuesday's long ride."]);
    expect(await screen.findByText(/Last imported at/)).toBeTruthy();
  });

  it("imports a ride file through the backend, then the replan banner; a refused file says why", async () => {
    const calls = mockApi({
      "GET /api/providers": links([]),
      "POST /api/activities/import": (_: unknown, init: RequestInit) =>
        (init.body as ArrayBuffer).byteLength > 3
          ? { format: "gpx", changed: ["s2"], messages: ["Moved Saturday's intervals to Sunday."], added: 1, activity: { name: "Dyke loop" } }
          : new Response(JSON.stringify({ error: "bad_request", reason: "That GPX file has no timed track points, so it's a route, not a ride." }), { status: 400 }),
      "GET /api/plan": emptyPlan,
    });
    render(<Connections />);
    await screen.findByRole("button", { name: "Import a ride file" });
    const input = screen.getByLabelText("Ride file") as HTMLInputElement;
    fireEvent.change(input, { target: { files: [new File(["<gpx>…</gpx>"], "Dyke loop.gpx")] } });
    await waitFor(() => expect(useToast.getState().toast?.text).toBe("Imported Dyke loop."));
    expect(calls.find((c) => c.method === "POST")!.path).toBe("/api/activities/import?fileName=Dyke%20loop.gpx");
    expect(usePlan.getState().lastChanges).toEqual(["Moved Saturday's intervals to Sunday."]);

    fireEvent.drop(screen.getByRole("region", { name: "Rides and workouts" }), { dataTransfer: { files: [new File(["x"], "route.gpx")] } });
    await waitFor(() => expect(useToast.getState().toast).toMatchObject({ text: "That GPX file has no timed track points, so it's a route, not a ride.", tone: "danger" }));
  });
});
