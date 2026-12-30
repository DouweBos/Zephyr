import { fireEvent, render, screen, within } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it } from "vitest";
import { RideControls } from "../src/app/ride/RideControls";
import { RideHud } from "../src/app/ride/RideHud";
import { RideRoutes } from "../src/app/ride/RideRoutes";
import { RideScreen, setRideOpener } from "../src/app/ride/RideScreen";
import { useWorldRoutes } from "../src/app/ride/catalog";
import { useRide } from "../src/app/ride/store";
import WORLD from "../../engine/catalog/world.json";
import { usePlan } from "../src/app/stores/plan";
import { useProfile } from "../src/app/stores/profile";
import { useToday } from "../src/app/stores/views";
import { mockApi } from "./fetch";
import { session, todayView, useFixtureCatalog } from "./fixtures";

const at = (path: string) => window.history.replaceState(null, "", path);

beforeEach(() => {
  useFixtureCatalog();
  useToday.setState({ data: todayView(), error: null, loading: false });
  useProfile.setState({ profile: { fields: {}, profile: {}, onboarded: true } });
  usePlan.setState({ plan: null, error: null, busy: null, loading: false });
  useRide.getState().close();
});

afterEach(() => setRideOpener(null));

describe("Zephyr Ride on the web", () => {
  it("lists the routes by style and opens one", () => {
    at("/app/ride");
    render(<RideRoutes />);
    expect(screen.getByRole("link", { name: /^Ride Polder Loop, 19\.4 km/ })).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "Classic climbs" }));
    expect(screen.queryByRole("link", { name: /^Ride Polder Loop/ })).toBeNull();
    const alpe = screen.getByRole("link", { name: /^Ride Alpe d'Huez/ });
    expect(screen.getByRole("img", { name: "Alpe d'Huez's elevation profile" })).toBeTruthy();
    fireEvent.click(alpe);
    expect(window.location.pathname).toBe("/app/ride/alpe-dhuez");
  });

  it("asks the server for the routes, without the engine", async () => {
    useWorldRoutes.setState({ routes: null, error: null, loading: false });
    const calls = mockApi({ "GET /api/world/routes": { routes: WORLD.routes.slice(0, 2) } });
    at("/app/ride");
    render(<RideRoutes />);
    expect(await screen.findByRole("link", { name: /^Ride Polder Ring/ })).toBeTruthy();
    expect(calls.map((c) => c.path)).toEqual(["/api/world/routes"]);
  });

  it("offers today's workout from Today and opens the ride list with it", () => {
    usePlan.setState({ plan: { revision: 1, engineVersion: "0.1.0", weeks: [], plan: null, sessions: [{ id: "s1", date: todayView().date, session: session("s1", "vo2-5x4") }] } as never });
    at("/app/ride?session=s1");
    render(<RideRoutes />);
    const card = screen.getByRole("region", { name: "Ride a workout" });
    expect(within(card).getByText(/VO2max 5×4 · /)).toBeTruthy();
    expect(within(card).getByRole("img", { name: /Workout profile/ })).toBeTruthy();
    expect(within(card).getByRole("link", { name: "Ride it on Polder Loop" }).getAttribute("href")).toBe("/app/ride/polder-loop?session=s1");
    // The workout rides along any route picked.
    expect(screen.getByRole("link", { name: /^Ride Harbour Crit/ }).getAttribute("href")).toBe("/app/ride/harbour-crit?session=s1");
  });

  it("shows power, heart rate, cadence, speed, the interval and the elevation", () => {
    const numbers = {
      power: 290, cadence: 92, heartRate: 151, speed: 34.24, distance: 5230, routeM: 5230, routeLength: 19380, elevation: 8.6,
      grade: 0.012, climbed: 14, seconds: 754, phase: 1, paused: 0, worldReady: 1, devices: 1, manual: 0,
    };
    const status = {
      isErg: true,
      workoutPart: { name: "VO2max 5×4" },
      intervalAverage: 284,
      player: {
        intervals: [{ kind: "warmup", durationSec: 900, lowWatts: 125, highWatts: 188 }, { kind: "interval", durationSec: 240, lowWatts: 288, highWatts: 288 }, { kind: "recovery", durationSec: 240, lowWatts: 125, highWatts: 125 }],
        currentIndex: 1, timeLeftInInterval: 95, timeLeft: 1600, targetWatts: 288, ergWatts: 288, nextTargetWatts: 125, isFinished: false, totalSec: 2700,
      },
    };
    render(<RideHud numbers={numbers} status={status} ftp={250} profile={[5, 8, 9, 6]} routeName="Polder Loop" />);
    expect(screen.getByLabelText("Power 290 W")).toBeTruthy();
    expect(screen.getByLabelText("Heart rate 151 bpm")).toBeTruthy();
    expect(screen.getByLabelText("Cadence 92 rpm")).toBeTruthy();
    expect(screen.getByLabelText("Speed 34.2 km/h")).toBeTruthy();
    expect(screen.getByLabelText("Distance 5.2 km")).toBeTruthy();
    const workout = screen.getByRole("region", { name: "Workout" });
    expect(within(workout).getByText("VO2max 5×4 · Interval 2 of 3")).toBeTruthy();
    expect(within(workout).getByText("ERG")).toBeTruthy();
    expect(within(workout).getByLabelText("Target 288 watts").textContent).toBe("288 W");
    expect(within(workout).getByLabelText("Interval time left").textContent).toBe("1:35");
    expect(within(workout).getByText("125 W")).toBeTruthy();
    expect(within(workout).getByText("26:40 left")).toBeTruthy();
    const elevation = screen.getByRole("region", { name: "Elevation" });
    expect(within(elevation).getByText("9 m · 1.2%")).toBeTruthy();
    expect(within(elevation).getByRole("img", { name: /Elevation profile of the route/ })).toBeTruthy();
  });

  it("says the browser can't draw the world without WebGPU or WebGL2", async () => {
    // The real opener: the site has the engine, but jsdom has neither WebGPU nor WebGL2.
    mockApi({});
    (globalThis.fetch as unknown as { mockImplementation: (f: (url: string) => Promise<Response>) => void }).mockImplementation(async (url) =>
      url === "/ride/manifest.json" ? new Response(JSON.stringify({ engine: true, base: "/ride/0123456789ab/" })) : new Response("", { status: 404 }),
    );
    at("/app/ride/polder-loop");
    render(<RideScreen />);
    expect(await screen.findByRole("heading", { name: "Zephyr Ride can't run here" })).toBeTruthy();
    expect(screen.getByText(/needs WebGPU or WebGL2/)).toBeTruthy();
    expect(screen.getByRole("link", { name: "Back to the routes" }).getAttribute("href")).toBe("/app/ride");
  });

  it("says riding needs Chrome or Edge for a trainer where there's no Web Bluetooth", () => {
    at("/app/ride");
    render(<RideRoutes />);
    expect(screen.getByText(/This browser can't connect a trainer: use Chrome or Edge/)).toBeTruthy();
    render(<RideControls bluetooth={false} name={() => null} />);
    fireEvent.click(screen.getByRole("button", { name: "Devices" }));
    expect(screen.getByText(/Use Chrome or Edge to ride with a trainer/)).toBeTruthy();
    expect(screen.getByRole("group", { name: "Your power" })).toBeTruthy();
  });
});
