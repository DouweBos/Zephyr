// Zephyr Ride's community challenges, served from the clock like the lobby: the same three for everyone at the same
// moment, their participants the simulated lobby's plus real sign-ups, and a signed-in rider's progress awarded here
// from their uploaded rides (spec/composites/zephyr-ride.md).
import type { ChallengesAnswer } from "@zephyr/api";
import { aeolia, type Challenge, challengeProgress, challengesAt, worldRoute } from "@zephyr/engine";
import type { Ctx } from "./context";
import { HttpError, json } from "./http";
import { loadRider } from "./planning/state";

/** Real riders who joined each challenge. */
async function joins(ctx: Ctx, ids: readonly string[]): Promise<Map<string, number>> {
  const { results } = await ctx.env.DB.prepare(
    `SELECT challenge_id, COUNT(*) AS n FROM challenge_signups WHERE challenge_id IN (${ids.map(() => "?").join(",")}) GROUP BY challenge_id`,
  )
    .bind(...ids)
    .all<{ challenge_id: string; n: number }>();
  return new Map(results.map((r) => [r.challenge_id, r.n]));
}

async function counted(ctx: Ctx): Promise<{ at: number; challenges: Challenge[] }> {
  const at = Math.floor(ctx.now / 1000);
  const challenges = challengesAt(at);
  const real = await joins(ctx, challenges.map((c) => c.id));
  return { at, challenges: challenges.map((c) => ({ ...c, participants: c.participants + (real.get(c.id) ?? 0) })) };
}

/** `GET /api/world/challenges`: this week's challenges, public. */
export async function getWorldChallenges(ctx: Ctx): Promise<Response> {
  return json((await counted(ctx)) satisfies ChallengesAnswer);
}

async function riderAnswer(ctx: Ctx): Promise<ChallengesAnswer> {
  const { at, challenges } = await counted(ctx);
  const rider = await loadRider(ctx.env, ctx.userId, ctx.now);
  const { results } = await ctx.env.DB.prepare("SELECT challenge_id FROM challenge_signups WHERE user_id = ?")
    .bind(ctx.userId)
    .all<{ challenge_id: string }>();
  const joined = new Set(results.map((r) => r.challenge_id));
  return {
    at,
    challenges: challenges.map((c) => {
      const lap = c.routeID ? (worldRoute(aeolia, c.routeID)?.lengthM ?? 0) : 0;
      return { ...c, rider: { ...challengeProgress(c, rider.activities, joined.has(c.id), lap), joined: joined.has(c.id) } };
    }),
  };
}

/** `GET /api/challenges`: this week's challenges with the rider's progress. */
export async function getChallenges(ctx: Ctx): Promise<Response> {
  return json(await riderAnswer(ctx));
}

/** `POST /api/challenges/:id/join`: joins a running challenge, answering them all as `GET /api/challenges` does. */
export async function postChallengeJoin(ctx: Ctx): Promise<Response> {
  const id = ctx.params[0]!;
  if (!challengesAt(Math.floor(ctx.now / 1000)).some((c) => c.id === id)) throw new HttpError("not_found");
  await ctx.env.DB.prepare("INSERT INTO challenge_signups (user_id, challenge_id, joined_at) VALUES (?, ?, ?) ON CONFLICT DO NOTHING")
    .bind(ctx.userId, id, ctx.now)
    .run();
  return json(await riderAnswer(ctx));
}
