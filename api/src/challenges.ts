// Zephyr Ride's community challenges: the week's distance (or the year's end), Route of the Week and Climb of the
// Week, the same for everyone at the same moment; signed in, each with the rider's progress from their uploaded rides.
import { z } from "zod";

export const Challenge = z.object({
  id: z.string(),
  kind: z.enum(["distance", "route", "climb"]),
  title: z.string(),
  detail: z.string(),
  /** ISO instants, UTC. */
  starts: z.string(),
  ends: z.string(),
  target: z.number(),
  unit: z.enum(["km", "laps", "ascents"]),
  routeID: z.string().optional(),
  segmentID: z.string().optional(),
  /** The lobby's riders taking part plus real sign-ups. */
  participants: z.number().int(),
});
export type Challenge = z.infer<typeof Challenge>;

/** The rider's part: kilometres, laps or ascents so far, whether they joined, and when the server awarded it. */
export const ChallengeRiderProgress = z.object({
  value: z.number(),
  joined: z.boolean(),
  completedAt: z.string().optional(),
  bestSeconds: z.number().int().optional(),
});
export type ChallengeRiderProgress = z.infer<typeof ChallengeRiderProgress>;

/** `GET /api/world/challenges` (public, no `rider`) and `GET /api/challenges` / `POST /api/challenges/:id/join`. */
export const ChallengesAnswer = z.object({
  /** Unix seconds the answer was worked out at. */
  at: z.number().int(),
  challenges: z.array(Challenge.extend({ rider: ChallengeRiderProgress.optional() })),
});
export type ChallengesAnswer = z.infer<typeof ChallengesAnswer>;
