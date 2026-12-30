import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { beforeEach, describe, expect, it } from "vitest";
import { useSession } from "../src/app/auth/session";
import { Library } from "../src/app/screens/Library";
import { WorkoutBuilder } from "../src/app/screens/WorkoutBuilder";
import { WorkoutDetail } from "../src/app/screens/WorkoutDetail";
import { useCatalog } from "../src/app/stores/catalog";
import { useToday } from "../src/app/stores/views";
import { useWorkouts } from "../src/app/stores/workouts";
import { mockApi } from "./fetch";
import { todayView, useFixtureCatalog } from "./fixtures";

beforeEach(() => {
  useFixtureCatalog();
  useWorkouts.setState({ workouts: null, error: null, loading: false });
  useToday.setState({ data: todayView(), error: null, loading: false });
});

describe("Library", () => {
  it("lets a signed-out rider browse and search the catalog, without New or Import", async () => {
    useSession.setState({ status: "signedOut" });
    mockApi({});
    render(<Library />);
    expect(screen.getByText("VO2max 5×4")).toBeTruthy();
    fireEvent.change(screen.getByLabelText("Search workouts"), { target: { value: "endur" } });
    expect(screen.queryByText("VO2max 5×4")).toBeNull();
    expect(screen.getByText("Endurance 60")).toBeTruthy();
    expect(screen.queryByText("New workout")).toBeNull();
  });

  it("says workouts need a connection when the catalog doesn't load", () => {
    useSession.setState({ status: "signedOut" });
    useCatalog.setState({ library: null, error: "offline", loading: false });
    mockApi({});
    render(<Library />);
    expect(screen.getByText("Workouts need a connection.")).toBeTruthy();
  });

  it("imports a dropped file through the backend, or shows a red banner saying why not", async () => {
    useSession.setState({ status: "signedIn" });
    mockApi({
      "GET /api/workouts": { workouts: [] },
      "POST /api/workouts/import": new Response(JSON.stringify({ error: "bad_request", reason: "“x.zwo” isn't a readable Zwift workout: no steps." }), { status: 400 }),
    });
    const { container } = render(<Library />);
    const input = container.querySelector('input[type="file"]') as HTMLInputElement;
    fireEvent.change(input, { target: { files: [new File(["<workout_file/>"], "x.zwo")] } });
    expect(await screen.findByRole("alert")).toBeTruthy();
    expect(screen.getByRole("alert").textContent).toContain("isn't a readable Zwift workout");
  });

  it("shows a catalog workout's lengths and steps in the rider's watts", () => {
    window.history.replaceState(null, "", "/app/library/end-60");
    useSession.setState({ status: "signedIn" });
    mockApi({});
    render(<WorkoutDetail />);
    expect(screen.getByRole("heading", { name: "Endurance 60" })).toBeTruthy();
    expect(screen.getByText("Your targets at 250 W FTP")).toBeTruthy();
  });
});

describe("Workout builder", () => {
  it("previews the notation on the backend and enables Save once it parses", async () => {
    window.history.replaceState(null, "", "/app/library/new");
    useSession.setState({ status: "signedIn" });
    const calls = mockApi({
      "POST /api/workouts/preview": {
        template: {},
        category: "threshold",
        kindTitle: "Threshold",
        durationSec: 3000,
        intensityFactor: 0.85,
        tss: 60,
        peakTarget: 1,
        zoneSeconds: [600, 0, 0, 2400, 0, 0, 0],
        steps: [{ kind: "steady", durationSec: 3000, powerLow: 1, powerHigh: 1, allOut: false, freeRide: false, maxSustainable: false, cues: [] }],
        workout: { indoor: { steps: [{ kind: "steady", durationSec: 3000, powerLow: 1, powerHigh: 1, zone: 4 }] } },
      },
    });
    render(<WorkoutBuilder />);
    fireEvent.change(screen.getByLabelText("Name"), { target: { value: "My threshold" } });
    fireEvent.change(screen.getByLabelText("Workout"), { target: { value: "wu10 2x(20@95, 5@55) cd5" } });
    expect(await screen.findByText("Threshold", {}, { timeout: 2000 })).toBeTruthy();
    expect(calls.find((c) => c.path === "/api/workouts/preview")!.body).toMatchObject({ notation: "wu10 2x(20@95, 5@55) cd5" });
    await waitFor(() => expect((screen.getByRole("button", { name: "Save" }) as HTMLButtonElement).disabled).toBe(false));
  });
});
