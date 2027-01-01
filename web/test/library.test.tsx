import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { beforeEach, describe, expect, it } from "vitest";
import { useSession } from "../src/app/auth/session";
import { Library } from "../src/app/screens/Library";
import { StrengthExerciseDetail, StrengthSessionDetail } from "../src/app/screens/StrengthDetail";
import { WorkoutBuilder } from "../src/app/screens/WorkoutBuilder";
import { WorkoutDetail } from "../src/app/screens/WorkoutDetail";
import { useCatalog } from "../src/app/stores/catalog";
import { useProfile } from "../src/app/stores/profile";
import { useStrength } from "../src/app/stores/strength";
import { useToday } from "../src/app/stores/views";
import { useWorkouts } from "../src/app/stores/workouts";
import { mockApi } from "./fetch";
import { todayView, useFixtureCatalog } from "./fixtures";

beforeEach(() => {
  useFixtureCatalog();
  useWorkouts.setState({ workouts: null, error: null, loading: false });
  useToday.setState({ data: todayView(), error: null, loading: false });
  useStrength.setState({ data: null, error: null, loading: false });
  useProfile.setState({ profile: { fields: { equipment: { value: "gym", updatedAt: 1 } }, profile: {}, onboarded: true } as never });
});

const strengthView = {
  equipment: "home",
  last: { squat: { performedAt: "2026-12-28T07:00:00Z", templateID: "str-a", isTimed: false, sets: [{ reps: 8, weightKg: 20 }, { reps: 8, weightKg: 20 }] } },
  next: { "str-a": { squat: { reps: 6, weightKg: 22.5, reason: "addWeight" }, row: { reps: 8, reason: "start" }, plank: { reps: 45, reason: "start" } } },
  recent: [],
  last28Days: 1,
};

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

describe("Strength library", () => {
  it("lists every strength session and filters by equipment, length and focus", () => {
    window.history.replaceState(null, "", "/app/library");
    useSession.setState({ status: "signedIn" });
    mockApi({ "GET /api/workouts": { workouts: [] } });
    render(<Library />);
    fireEvent.click(screen.getByRole("button", { name: "Strength" }));
    // Gym, from the profile: the bodyweight-only session waits under Bodyweight.
    expect(screen.getByRole("button", { name: "Gym" }).getAttribute("aria-pressed")).toBe("true");
    expect(screen.getByText("4 sessions")).toBeTruthy();
    expect(screen.queryByText("Bodyweight A")).toBeNull();
    expect(screen.getByText("New to lifting")).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "Bodyweight" }));
    expect(screen.getByText("5 sessions")).toBeTruthy();
    expect(screen.getByText("Bodyweight A")).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "Up to 30 min" }));
    expect(screen.getByText("3 sessions")).toBeTruthy();
    expect(screen.queryByText("Lower Body")).toBeNull();
    const focus = screen.getByRole("group", { name: "Focus" });
    fireEvent.click(within(focus).getByRole("button", { name: "Core" }));
    expect(screen.getByText("1 session")).toBeTruthy();
    expect(screen.getByRole("link", { name: /Core/ }).getAttribute("href")).toBe("/app/library/strength/str-core?equipment=none");
    fireEvent.click(within(focus).getByRole("button", { name: "Lower body" }));
    expect(screen.getByText("No sessions match")).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "Clear filters" }));
    expect(screen.getByText("5 sessions")).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "Exercises" }));
    expect(screen.getByRole("region", { name: "Horizontal pull" }).textContent).toContain("Towel Row");
    expect(screen.getByText("4 exercises")).toBeTruthy();
  });

  it("shows a strength session's exercises for the equipment chosen", async () => {
    window.history.replaceState(null, "", "/app/library/strength/str-a?equipment=home");
    useSession.setState({ status: "signedIn" });
    mockApi({ "GET /api/strength": strengthView });
    render(<StrengthSessionDetail />);
    expect(screen.getByRole("heading", { name: "Exercises · Home" })).toBeTruthy();
    expect(screen.getByText("Goblet Squat")).toBeTruthy();
    expect(screen.getByText("Hold the weight at your chest.")).toBeTruthy();
    expect(screen.getByText("3 × 45 s")).toBeTruthy();
    expect(screen.getByText("RPE 7.5 · 150 s rest")).toBeTruthy();
    expect(await screen.findByText("Next 6 × 22.5 kg")).toBeTruthy();
    expect(screen.queryByRole("button", { name: /Start/ })).toBeNull();
    expect(screen.getByText(/Start it in Zephyr on your Mac or iPhone/)).toBeTruthy();
    cleanup();

    // Another equipment reads its own variants, without targets worked out for home.
    window.history.replaceState(null, "", "/app/library/strength/str-a?equipment=gym");
    render(<StrengthSessionDetail />);
    expect(screen.getByRole("heading", { name: "Exercises · Gym" })).toBeTruthy();
    expect(screen.getByText("Back Squat")).toBeTruthy();
    expect(screen.queryByText(/^Next/)).toBeNull();
  });

  it("shows an exercise's variants, its last time and the sessions that use it", async () => {
    window.history.replaceState(null, "", "/app/library/exercises/squat?equipment=home");
    useSession.setState({ status: "signedIn" });
    mockApi({ "GET /api/strength": strengthView });
    render(<StrengthExerciseDetail />);
    expect(screen.getByRole("heading", { name: "Goblet Squat" })).toBeTruthy();
    expect(screen.getByText("Back Squat")).toBeTruthy();
    expect(screen.getByText("Tempo Squat")).toBeTruthy();
    expect((await screen.findByRole("region", { name: "Last time" })).textContent).toContain("8 × 20 kg, 8 × 20 kg");
    expect(screen.getByRole("link", { name: /Lower Body/ }).getAttribute("href")).toBe("/app/library/strength/str-lower?equipment=home");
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
