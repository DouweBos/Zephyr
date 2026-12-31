// Zephyr Ride's segment results on the server: each rider's best effort on every segment, kept with its trace as
// uploads are judged, and handed to a ride so it can replay the best as a ghost (spec/composites/segment-ghost.md).
import type { ServedSegment } from "@zephyr/api";
import type { Activity } from "@zephyr/engine";
import type { Ctx } from "./context";
import type { Env } from "./env";
import { json } from "./http";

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
  segment_id: string;
  seconds: number;
  ridden_at: string;
  erg: number;
  trace: string;
}

/** The rider's best on each segment they've ridden. */
export async function riderBests(env: Env, userId: string): Promise<ServedSegment[]> {
  const { results } = await env.DB.prepare("SELECT segment_id, seconds, ridden_at, erg, trace FROM segment_bests WHERE user_id = ? ORDER BY segment_id")
    .bind(userId)
    .all<BestRow>();
  return results.map((r) => ({
    segmentID: r.segment_id,
    best: { seconds: r.seconds, riddenAt: r.ridden_at, erg: r.erg === 1, trace: JSON.parse(r.trace) as number[] },
  }));
}

/** `GET /api/world/segments`: the signed-in rider's best on every segment they've ridden, with its trace. */
export async function getSegments(ctx: Ctx): Promise<Response> {
  return json({ segments: await riderBests(ctx.env, ctx.userId) });
}

/** How a rider shows on a segment's board: their first name. */
export function riderName(name: string | undefined): string {
  return name?.trim().split(/\s+/)[0] || "Rider";
}
