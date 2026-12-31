// Zephyr Ride's segment results on the server: each rider's best effort on every segment, kept with its trace as
// uploads are judged, and handed to a ride so it can replay the best as a ghost (spec/composites/segment-ghost.md).
import { type BoardEntry, SegmentsQuery, type ServedSegment } from "@zephyr/api";
import { type Activity, aeolia, islandBoard, worldRoute } from "@zephyr/engine";
import type { Ctx } from "./context";
import type { Env } from "./env";
import { HttpError, json } from "./http";

interface TracedEffort {
  segmentID: string;
  seconds: number;
  erg?: boolean;
  trace?: number[];
}

/** The ride's efforts that carry a trace, the fastest per segment. */
function fastestTraced(activity: Activity): (TracedEffort & { trace: number[] })[] {
  const best = new Map<string, TracedEffort & { trace: number[] }>();
  for (const e of (activity.segmentEfforts ?? []) as TracedEffort[]) {
    if (!e.trace || e.trace.length !== 101 || !(e.seconds > 0)) continue;
    const traced = { ...e, trace: e.trace };
    const held = best.get(e.segmentID);
    if (!held || e.seconds < held.seconds) best.set(e.segmentID, traced);
  }
  return [...best.values()];
}

/** Writes keeping each segment's fastest effort of the rider's, these rides' included; a slower one changes nothing. */
export function segmentBestWrites(env: Env, userId: string, name: string, rides: Activity[], nowMs: number): D1PreparedStatement[] {
  return rides.flatMap((ride) =>
    fastestTraced(ride).map((e) =>
      env.DB.prepare(
        `INSERT INTO segment_bests (user_id, segment_id, seconds, ridden_at, activity_id, erg, name, trace, updated_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT(user_id, segment_id) DO UPDATE SET seconds = excluded.seconds, ridden_at = excluded.ridden_at,
           activity_id = excluded.activity_id, erg = excluded.erg, name = excluded.name, trace = excluded.trace,
           updated_at = excluded.updated_at
         WHERE excluded.seconds < segment_bests.seconds`,
      ).bind(userId, e.segmentID, e.seconds, ride.startDate, ride.id, e.erg ? 1 : 0, name, JSON.stringify(e.trace.map(round2)), nowMs),
    ),
  );
}

const round2 = (v: number) => Math.round(v * 100) / 100;

/** The activity as it's stored: traces live with the rider's bests, not on every ride. */
export function withoutTraces(activity: Activity): Activity {
  if (!activity.segmentEfforts) return activity;
  return { ...activity, segmentEfforts: (activity.segmentEfforts as TracedEffort[]).map(({ trace: _, ...rest }) => rest) };
}

interface BestRow {
  user_id: string;
  segment_id: string;
  seconds: number;
  ridden_at: string;
  erg: number;
  name: string;
  trace: string;
}

/** Every rider's best on `ids`, by segment. */
async function bestsOn(env: Env, ids: readonly string[]): Promise<Map<string, BestRow[]>> {
  const out = new Map<string, BestRow[]>();
  if (ids.length === 0) return out;
  const { results } = await env.DB.prepare(
    `SELECT user_id, segment_id, seconds, ridden_at, erg, name, trace FROM segment_bests WHERE segment_id IN (${ids.map(() => "?").join(",")})`,
  )
    .bind(...ids)
    .all<BestRow>();
  for (const r of results) out.set(r.segment_id, [...(out.get(r.segment_id) ?? []), r]);
  return out;
}

/** The island's riders and every real rider's best on a segment, fastest first, `userId`'s marked as yours. */
export function board(segmentID: string, rows: readonly BestRow[], userId: string): BoardEntry[] {
  const real = rows.map((r): BoardEntry => (r.user_id === userId ? { name: r.name, seconds: r.seconds, you: true } : { name: r.name, seconds: r.seconds }));
  return [...islandBoard(segmentID), ...real].sort((a, b) => a.seconds - b.seconds);
}

/** The segments `route` rides, or every one of the island's. */
function segmentIDs(route: string | undefined): string[] {
  if (route === undefined) return aeolia.segmentIDs;
  const found = worldRoute(aeolia, route);
  if (!found) throw new HttpError("not_found");
  return [...new Set(found.segments.map((s) => s.id))];
}

/** The rider's best and the leaderboard on each of `ids`. */
export async function servedSegments(env: Env, userId: string, ids: readonly string[]): Promise<ServedSegment[]> {
  const bests = await bestsOn(env, ids);
  return ids.map((id) => {
    const rows = bests.get(id) ?? [];
    const mine = rows.find((r) => r.user_id === userId);
    return {
      segmentID: id,
      best: mine ? { seconds: mine.seconds, riddenAt: mine.ridden_at, erg: mine.erg === 1, trace: JSON.parse(mine.trace) as number[] } : null,
      board: board(id, rows, userId),
    };
  });
}

/** `GET /api/world/segments?route`: the rider's best on each segment with its trace, and each one's leaderboard. */
export async function getSegments(ctx: Ctx): Promise<Response> {
  const query = SegmentsQuery.safeParse({ route: ctx.url.searchParams.get("route") ?? undefined });
  if (!query.success) throw new HttpError("bad_request");
  return json({ segments: await servedSegments(ctx.env, ctx.userId, segmentIDs(query.data.route)) });
}

/** How a rider shows on a segment's board: their first name. */
export function riderName(name: string | undefined): string {
  return name?.trim().split(/\s+/)[0] || "Rider";
}
