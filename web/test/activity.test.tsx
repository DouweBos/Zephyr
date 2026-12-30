import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { beforeEach, describe, expect, it } from "vitest";
import { ActivityDetail } from "../src/app/screens/ActivityDetail";
import { Today } from "../src/app/screens/Today";
import { usePlan } from "../src/app/stores/plan";
import { useProfile } from "../src/app/stores/profile";
import { useToast } from "../src/app/stores/toast";
import { useToday } from "../src/app/stores/views";
import { projectTrack } from "../src/app/ui/RouteMap";
import { mockApi } from "./fetch";
import { at, todayView, useFixtureCatalog } from "./fixtures";

const seconds = Array.from({ length: 1200 }, (_, i) => i);
const detail = (extra: Record<string, unknown> = {}) => ({
  id: "strava-5",
  source: "strava",
  name: "Morning Ride",
  sport: "ride",
  startDate: at(7),
  durationSec: 1200,
  laps: [],
  tss: 40,
  normalizedPower: 230,
  streams: {
    time: seconds,
    power: seconds.map((s) => 200 + (s % 60)),
    heartRate: seconds.map(() => 140),
    cadence: seconds.map(() => 90),
    distance: seconds.map((s) => s * 9),
  },
  track: [
    [52.0, 5.0],
    [52.01, 5.02],
    [52.0, 5.04],
  ],
  review: {
    sessionId: "s1",
    verdict: "cutShort",
    compliance: {
      intervals: [
        { index: 1, seconds: 240, averageWatts: 290, targetWatts: 288, allOut: false },
        { index: 3, seconds: 240, averageWatts: 230, targetWatts: 288, allOut: false },
      ],
      loadRatio: 0.45,
      plannedTSS: 80,
      actualTSS: 36,
      timeInZone: { "2": 600, "5": 480 },
    },
  },
  ...extra,
});

beforeEach(() => {
  useFixtureCatalog();
  window.history.replaceState(null, "", "/app/activities/strava-5");
  usePlan.setState({ plan: null, busy: null, lastChanges: [] });
  useProfile.setState({ profile: { fields: {}, profile: {}, onboarded: true } });
  useToast.setState({ toast: null });
});

describe("Activity detail", () => {
  it("shows time in power and heart-rate zones, the laps, and View on Strava for a ride from Strava", async () => {
    const laps = [
      { startSec: 0, durationSec: 600, avgPower: 210, avgHeartRate: 138 },
      { startSec: 600, durationSec: 600, avgPower: 250, avgHeartRate: 151 },
    ];
    mockApi({ "GET /api/activities/strava-5": detail({ externalId: "12345", laps, zones: { power: { "2": 300, "3": 900 }, heartRate: { "2": 1200 } } }) });
    render(<ActivityDetail />);
    const zones = await screen.findByRole("region", { name: "Time in zones, this ride" });
    expect(zones.textContent).toContain("Power");
    expect(within(zones).getByLabelText("Zone 3, Tempo: 15 min")).toBeTruthy();
    expect(screen.getByLabelText("Heart rate zone 2, Aerobic: 20 min")).toBeTruthy();
    expect(screen.getByLabelText("Lap 2: 10:00, 250 watts, 151 bpm")).toBeTruthy();
    const link = screen.getByRole("link", { name: "View on Strava" });
    expect(link.getAttribute("href")).toBe("https://www.strava.com/activities/12345");
  });

  it("leaves out zones without streams, one lap, and the Strava link for a ride from elsewhere", async () => {
    mockApi({
      "GET /api/activities/strava-5": detail({ source: "zephyr", externalId: "12345", laps: [{ startSec: 0, durationSec: 1200 }], zones: { power: {}, heartRate: {} } }),
    });
    render(<ActivityDetail />);
    await screen.findByRole("region", { name: "How hard was it?" });
    expect(screen.queryByRole("region", { name: "Time in zones, this ride" })).toBeNull();
    expect(screen.queryByRole("region", { name: "Laps" })).toBeNull();
    expect(screen.queryByRole("link", { name: "View on Strava" })).toBeNull();
  });

  it("shows How it went with compliance, each interval against its target and the week's verdict", async () => {
    mockApi({ "GET /api/activities/strava-5": detail() });
    render(<ActivityDetail />);
    const card = await screen.findByRole("region", { name: "How it went" });
    expect(card.textContent).toContain("Compliance");
    expect(card.textContent).toContain("Under half its load: the week looks for a day to ride it again.");
    expect(screen.getByLabelText("Interval 1, on target: target 288 watts, ridden 290 watts")).toBeTruthy();
    expect(screen.getByLabelText("Interval 2, off target: target 288 watts, ridden 230 watts")).toBeTruthy();
    expect(screen.getByLabelText(/Zone 5, VO2max: 8 min/)).toBeTruthy();
  });

  it("draws a chart per stream with its average and highest, and the route from its track", async () => {
    mockApi({ "GET /api/activities/strava-5": detail() });
    render(<ActivityDetail />);
    expect(await screen.findByRole("img", { name: /^Power: average 2\d\d W, highest 259 W$/ })).toBeTruthy();
    expect(screen.getByRole("img", { name: "Heart rate: average 140 bpm, highest 140 bpm" })).toBeTruthy();
    expect(screen.getByRole("img", { name: "Cadence: average 90 rpm, highest 90 rpm" })).toBeTruthy();
    expect(screen.getByRole("img", { name: /^Speed: average 3\d\.\d km\/h/ })).toBeTruthy();
    expect(screen.getByRole("img", { name: /Map of the ride's route/ })).toBeTruthy();
  });

  it("leaves out the map and charts for an activity without a track or streams", async () => {
    mockApi({ "GET /api/activities/strava-5": detail({ track: undefined, streams: undefined, review: null }) });
    render(<ActivityDetail />);
    await screen.findByRole("region", { name: "How hard was it?" });
    expect(screen.queryByRole("region", { name: "Route" })).toBeNull();
    expect(screen.queryByRole("region", { name: "Power" })).toBeNull();
    expect(screen.queryByRole("region", { name: "How it went" })).toBeNull();
  });

  it("keeps the track's proportions, north up", () => {
    const { points } = projectTrack([
      [52.0, 5.0],
      [52.01, 5.0],
    ]);
    expect(points[0]![0]).toBeCloseTo(points[1]![0]);
    expect(points[1]![1]).toBeLessThan(points[0]![1]);
  });

  it("sends the effort rating and shows what the replan changed on Today until dismissed", async () => {
    const calls = mockApi({
      "GET /api/activities/strava-5": detail(),
      "PATCH /api/activities/strava-5": { changed: ["s2"], messages: ["Thursday's ride eases after a hard effort."], activity: { sessionRPE: 9 } },
      "GET /api/today": todayView(),
    });
    render(<ActivityDetail />);
    fireEvent.click(await screen.findByRole("button", { name: "Effort 9 of 10" }));
    await waitFor(() => expect(calls.find((c) => c.method === "PATCH")?.body).toEqual({ sessionRPE: 9 }));
    await waitFor(() => expect(screen.getByRole("button", { name: "Effort 9 of 10" }).getAttribute("aria-pressed")).toBe("true"));
    expect(usePlan.getState().lastChanges).toEqual(["Thursday's ride eases after a hard effort."]);

    useToday.setState({ data: todayView(), error: null, loading: false });
    render(<Today />);
    const banner = screen.getByRole("status", { name: "Your plan changed" });
    expect(banner.textContent).toContain("Thursday's ride eases after a hard effort.");
    fireEvent.click(screen.getByRole("button", { name: "Dismiss" }));
    expect(screen.queryByRole("status", { name: "Your plan changed" })).toBeNull();
  });
});
