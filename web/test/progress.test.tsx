import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { beforeEach, describe, expect, it } from "vitest";
import { Achievements } from "../src/app/screens/Achievements";
import { ActivityDetail } from "../src/app/screens/ActivityDetail";
import { Progress } from "../src/app/screens/Progress";
import { useAchievements, useProgress, useToday } from "../src/app/stores/views";
import { mockApi } from "./fetch";
import { at, todayView, useFixtureCatalog } from "./fixtures";

const point = (fitness: number) => ({ date: at(0), tss: 50, fitness, fatigue: fitness + 5, form: -5 });
const progress = (range = "12w", activities = 12) => ({
  range,
  fitness: [point(40), point(45), point(50)],
  forecast: [point(52)],
  powerCurve: { "5": 900, "60": 450, "300": 320, "1200": 270 },
  riderProfile: { scores: [{ dimension: "ftp", watts: 256, wattsPerKg: 3.6, ratioToFTP: 1, rawScore: 48, date: at(0), isHandSet: false }], missing: ["neuromuscular"], strengths: [], sex: "male" },
  ftp: 256,
  estimate: { criticalPower: 260, wPrime: 18000, eFTP: 252, method: "criticalPower", pointsUsed: 4 },
  prediction: { date: at(0), low: 262, high: 270, fitnessChange: 5, basis: "typical" },
  weeklyLoad: [{ start: "2026-12-21", tss: 380, plannedTSS: 400 }],
  totals: { activities, seconds: 36000, distanceM: 300000, elevationM: 2400, tss: 900 },
  zones: { "1": 3600, "2": 18000, "4": 1800 },
  bests: [{ seconds: 300, watts: 320, previous: 300 }],
});

beforeEach(() => {
  useProgress.setState({ data: null, error: null, loading: false, range: "12w" });
  useToday.setState({ data: todayView(), error: null, loading: false });
  useAchievements.setState({ data: null, error: null, loading: false });
});

describe("Progress", () => {
  it("draws fitness, the power curve, zones with their labels and the FTP prediction", async () => {
    mockApi({ "GET /api/progress": progress() });
    render(<Progress />);
    expect(await screen.findByRole("img", { name: "Fitness 50, fatigue 55, form -5" })).toBeTruthy();
    expect(screen.getByRole("img", { name: /Power curve: 5 s 900 watts/ })).toBeTruthy();
    expect(screen.getByLabelText("Zone 2, Endurance: 5 h")).toBeTruthy();
    expect(screen.getByText("262–270 W")).toBeTruthy();
  });

  it("asks the backend again for a new range", async () => {
    const calls = mockApi({ "GET /api/progress": (_b: unknown) => progress() });
    render(<Progress />);
    await screen.findByText("Totals");
    fireEvent.click(screen.getByRole("button", { name: "Year" }));
    await waitFor(() => expect(calls.some((c) => c.path === "/api/progress?range=1y")).toBe(true));
  });

  it("says No rides yet with Connect a service before any ride", async () => {
    mockApi({ "GET /api/progress": { ...progress(), fitness: [], totals: { activities: 0, seconds: 0, distanceM: 0, elevationM: 0, tss: 0 } } });
    render(<Progress />);
    expect(await screen.findByText("No rides yet")).toBeTruthy();
    expect(screen.getByRole("button", { name: /Connect a service/ })).toBeTruthy();
  });
});

describe("Strength history", () => {
  it("a strength session's detail shows its sets", async () => {
    useFixtureCatalog();
    window.history.replaceState(null, "", "/app/activities/z-str");
    const set = (id: string, reps: number, weightKg: number) => ({ id, reps, weightKg, completed: true });
    mockApi({
      "GET /api/activities/z-str": {
        id: "z-str",
        source: "zephyr",
        name: "Whole Body A",
        sport: "strength",
        startDate: at(7),
        durationSec: 2400,
        laps: [],
        review: null,
        zones: { power: {}, heartRate: {} },
        strength: {
          id: "log-1",
          templateID: "str-a",
          performedAt: at(7),
          durationMinutes: 40,
          equipment: "gym",
          notes: "",
          updatedAt: at(8),
          exercises: [
            { exerciseID: "squat", sets: [set("1", 8, 22.5), set("2", 8, 22.5), set("3", 8, 0)] },
            { exerciseID: "plank", isTimed: true, replaces: "row", sets: [set("4", 45, 0)] },
            { exerciseID: "calf-raise", skipped: true, sets: [] },
          ],
        },
      },
    });
    render(<ActivityDetail />);
    const card = await screen.findByRole("region", { name: "Sets" });
    expect(within(card).getByText("Back Squat")).toBeTruthy();
    expect(within(card).getAllByText("8 × 22.5 kg")).toHaveLength(2);
    expect(within(card).getByText("8 reps")).toBeTruthy();
    expect(within(card).getByText("Weighted Plank")).toBeTruthy();
    expect(within(card).getByText("for Barbell Row")).toBeTruthy();
    expect(within(card).getByText("45 s")).toBeTruthy();
    expect(within(card).getByText("Standing Calf Raise")).toBeTruthy();
    expect(within(card).getByText("Skipped")).toBeTruthy();
    expect(within(card).getByText("4 sets done · 360 kg volume")).toBeTruthy();
  });
});

describe("Achievements", () => {
  it("lists badges by group, earned and not", async () => {
    mockApi({
      "GET /api/achievements": {
        awards: [],
        level: { number: 3, xp: 2600, startXP: 2500, nextXP: 4500 },
        routeBadges: [],
        streak: 2,
        bestStreak: 9,
        achievements: [
          { id: "a", title: "First ride", detail: "Ride once.", symbol: "bicycle", group: "training", earned: [at(0)] },
          { id: "b", title: "Ten in a row", detail: "Keep the plan ten days.", symbol: "flame", group: "consistency", earned: [], progressLabel: "2 of 10" },
        ],
      },
    });
    render(<Achievements />);
    expect(await screen.findByLabelText("First ride, earned")).toBeTruthy();
    expect(screen.getByLabelText("Ten in a row, not earned yet")).toBeTruthy();
    expect(screen.getByText("2 of 10")).toBeTruthy();
  });
});
