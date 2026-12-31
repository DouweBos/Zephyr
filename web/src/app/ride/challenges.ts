// The week's community challenges, as the server answers them: with the rider's progress signed in
// (`GET /api/challenges`), the public week otherwise, and offline the same seeded week from the engine, without progress.
import type { ChallengesAnswer } from "@zephyr/api";
import { challengesAt } from "../lib/engine";
import { create } from "zustand";
import { api, ApiError, failureText } from "../lib/api";

export type RideChallenge = ChallengesAnswer["challenges"][number];

interface ChallengesState {
  challenges: RideChallenge[] | null;
  offline: boolean;
  joining: string | null;
  error: string | null;
  load: () => Promise<void>;
  join: (id: string) => Promise<void>;
}

export const useChallenges = create<ChallengesState>((set, get) => ({
  challenges: null,
  offline: false,
  joining: null,
  error: null,
  load: async () => {
    try {
      set({ challenges: (await api<ChallengesAnswer>("/challenges")).challenges, offline: false });
    } catch (err) {
      if (err instanceof ApiError && (err.status === 401 || err.status === 403)) {
        try {
          set({ challenges: (await api<ChallengesAnswer>("/world/challenges", { auth: false })).challenges, offline: false });
          return;
        } catch {
          // Falls through to the seeded week.
        }
      }
      if (!get().challenges || get().offline) set({ challenges: challengesAt(Date.now() / 1000), offline: true });
    }
  },
  join: async (id) => {
    set({ joining: id, error: null });
    try {
      set({ challenges: (await api<ChallengesAnswer>(`/challenges/${id}/join`, { method: "POST" })).challenges, joining: null });
    } catch (err) {
      set({ joining: null, error: failureText(err) });
    }
  },
}));

export const CHALLENGE_LABELS: Record<RideChallenge["kind"], string> = { distance: "This week", route: "Route of the Week", climb: "Climb of the Week" };

export const challengeLabel = (c: RideChallenge) => (c.id.startsWith("year-end") ? "Year's end" : CHALLENGE_LABELS[c.kind]);

/** Days left counting today, as the server counts them. */
export const daysLeft = (c: RideChallenge, now = Date.now()) => Math.max(0, Math.ceil((Date.parse(c.ends) - now) / 86_400_000));

/** "312 of 500 km", "1 of 1 lap". */
export function progressText(c: RideChallenge, value: number): string {
  if (c.unit === "km") return `${Math.floor(value)} of ${c.target} km`;
  const word = c.unit === "laps" ? "lap" : "ascent";
  return `${Math.floor(value)} of ${c.target} ${c.target === 1 ? word : `${word}s`}`;
}

/** "1,210 riders · 3 days left", or "Last day". */
export function peopleText(c: RideChallenge, now = Date.now()): string {
  const days = daysLeft(c, now);
  return `${c.participants.toLocaleString("en-GB")} riders · ${days <= 1 ? "Last day" : `${days} days left`}`;
}
