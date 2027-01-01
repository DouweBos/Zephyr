import type { TodayView } from "@zephyr/api";
import { dayString } from "../src/app/lib/dates";
// The backend expands the catalog; the tests ask the engine for the same answer.
import { Library, PACERS, servedCatalog } from "@zephyr/engine";
import { ServedLibrary } from "../src/app/lib/library";
import { useCatalog } from "../src/app/stores/catalog";
import { useWorldClimbs, useWorldRoutes } from "../src/app/ride/catalog";
import { usePacers } from "../src/app/ride/pacers";
import WORLD from "../../engine/catalog/world.json";

export const CATALOG = {
  version: "1",
  workouts: [
    { id: "end-60", name: "Endurance 60", category: "endurance", family: "end", summary: "Steady Zone 2.", notation: "wu10 40@65 cd10" },
    { id: "vo2-5x4", name: "VO2max 5×4", category: "vo2max", family: "vo2", summary: "Five hard fours.", notation: "wu15 5x(4@115, 4@50) cd10" },
  ],
  exercises: [
    {
      id: "squat",
      pattern: "squat",
      variants: {
        gym: { name: "Back Squat", cue: "Brace, sit between the hips.", isLoaded: true },
        home: { name: "Goblet Squat", cue: "Hold the weight at your chest.", isLoaded: true },
        none: { name: "Tempo Squat", cue: "Three seconds down.", isLoaded: false },
      },
    },
    {
      id: "row",
      pattern: "horizontalPull",
      variants: {
        gym: { name: "Barbell Row", cue: "Pull to the belly.", isLoaded: true },
        home: { name: "One-Arm Dumbbell Row", cue: "Hand on the bench.", isLoaded: true },
        none: { name: "Towel Row", cue: "Lean back from a door.", isLoaded: false },
      },
    },
    {
      id: "plank",
      pattern: "antiExtension",
      variants: {
        gym: { name: "Weighted Plank", cue: "Plate on the back.", isLoaded: true },
        home: { name: "Plank", cue: "Ribs down, squeeze the glutes.", isLoaded: false },
        none: { name: "Plank", cue: "Ribs down, squeeze the glutes.", isLoaded: false },
      },
    },
    {
      id: "calf-raise",
      pattern: "calf",
      variants: {
        gym: { name: "Standing Calf Raise", cue: "Full range, slow down.", isLoaded: true },
        home: { name: "Single-Leg Calf Raise", cue: "Hold a dumbbell.", isLoaded: true },
        none: { name: "Calf Raise", cue: "Pause at the top.", isLoaded: false },
      },
    },
  ],
  strengthSessions: [
    {
      id: "str-a",
      name: "Whole Body A",
      phase: "foundation",
      focus: "wholeBody",
      summary: "Squat, row and plank.",
      exercises: [
        { exerciseID: "squat", sets: 4, reps: 6, isTimed: false, rpe: 7.5, restSec: 150 },
        { exerciseID: "row", sets: 3, reps: 8, isTimed: false, rpe: 7, restSec: 90 },
        { exerciseID: "plank", sets: 3, reps: 45, isTimed: true, rpe: 6, restSec: 45 },
      ],
    },
    {
      id: "str-lower",
      name: "Lower Body",
      phase: "foundation",
      focus: "lowerBody",
      summary: "Heavy squats.",
      exercises: [{ exerciseID: "squat", sets: 8, reps: 5, isTimed: false, rpe: 8, restSec: 240 }],
    },
    {
      id: "str-novice-a",
      name: "First Strength A",
      phase: "foundation",
      focus: "wholeBody",
      summary: "Learn the moves.",
      novice: true,
      exercises: [
        { exerciseID: "squat", sets: 2, reps: 8, isTimed: false, rpe: 6, restSec: 60 },
        { exerciseID: "row", sets: 2, reps: 10, isTimed: false, rpe: 6, restSec: 60 },
      ],
    },
    {
      id: "str-bodyweight-a",
      name: "Bodyweight A",
      phase: "foundation",
      focus: "wholeBody",
      summary: "No kit at all.",
      equipment: ["none"],
      exercises: [
        { exerciseID: "squat", sets: 3, reps: 12, isTimed: false, rpe: 7, restSec: 60 },
        { exerciseID: "plank", sets: 3, reps: 40, isTimed: true, rpe: 6, restSec: 40 },
      ],
    },
    {
      id: "str-core",
      name: "Core",
      phase: "mobility",
      focus: "core",
      summary: "Planks and calves.",
      exercises: [
        { exerciseID: "plank", sets: 3, reps: 45, isTimed: true, rpe: 6, restSec: 45 },
        { exerciseID: "calf-raise", sets: 2, reps: 15, isTimed: false, rpe: 6, restSec: 45 },
      ],
    },
  ],
};

export function useFixtureCatalog() {
  useCatalog.setState({ library: new ServedLibrary(servedCatalog(new Library(CATALOG as never))), error: null, loading: false });
  useWorldRoutes.setState({ routes: WORLD.routes as never, error: null, loading: false });
  useWorldClimbs.setState({ climbs: WORLD.climbs as never, loading: false });
  usePacers.setState({ pacers: PACERS, loading: false });
}

const TODAY = dayString(new Date());
export const at = (h: number) => new Date(`${TODAY}T${String(h).padStart(2, "0")}:00:00`).toISOString();

export const session = (id: string, templateID: string, extra: Record<string, unknown> = {}) => ({
  id,
  date: at(12),
  kind: { ride: { templateID, variant: "indoor" as const } },
  plannedTSS: 60,
  durationMinutes: 60,
  status: "planned" as const,
  isKey: false,
  ...extra,
});

export function todayView(patch: Partial<TodayView> = {}): TodayView {
  return {
    date: TODAY,
    onboarded: true,
    readiness: {
      score: 72,
      level: "ready",
      factors: [{ title: "Form", detail: "Fresh", points: 4 }],
      health: [],
      headline: "You're ready to train",
      advice: "A good day for the hard session.",
    },
    sessions: [session("s1", "vo2-5x4", { isKey: true })],
    advice: { move: null, addedLoad: null },
    weather: [],
    block: null,
    week: {
      start: at(0),
      phase: "build",
      cycle: 1,
      weekInCycle: 2,
      targetTSS: 400,
      sessions: [session("s1", "vo2-5x4")],
      plannedTSS: 400,
      plannedMinutes: 420,
    },
    form: { date: at(0), tss: 0, fitness: 50, fatigue: 55, form: -5, state: "neutral", title: "Neutral", advice: "Train as planned." },
    ftp: 250,
    level: { number: 3, xp: 2600, startXP: 2500, nextXP: 4500 },
    streak: 4,
    comingUp: [],
    recent: [],
    ...patch,
  } as TodayView;
}
