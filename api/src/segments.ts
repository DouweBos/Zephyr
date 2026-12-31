// Zephyr Ride's segment results as the server keeps them: each rider's best effort on every segment, with the trace
// the ride replays as its ghost (spec/composites/segment-ghost.md).
import { z } from "zod";

/** Seconds elapsed at each hundredth of a segment, 0 first and the effort's time last. */
export const SegmentTrace = z.array(z.number().nonnegative()).length(101);

/** Your best effort on a segment: its time, when it was ridden and its trace. */
export const SegmentBest = z.object({
  seconds: z.number().positive(),
  riddenAt: z.string(),
  erg: z.boolean(),
  trace: SegmentTrace,
});
export type SegmentBest = z.infer<typeof SegmentBest>;

/** One rider on a segment's leaderboard: the island's riders and real riders by first name, you marked. */
export const BoardEntry = z.object({ name: z.string(), seconds: z.number().positive(), you: z.boolean().optional() });
export type BoardEntry = z.infer<typeof BoardEntry>;

/** One of the island's segments as the ride wants it: your best and its leaderboard, fastest first. */
export const ServedSegment = z.object({
  segmentID: z.string(),
  best: SegmentBest.nullable(),
  board: z.array(BoardEntry),
});
export type ServedSegment = z.infer<typeof ServedSegment>;

/** `?route=<id>`: only the segments that route rides; every segment of the island without it. */
export const SegmentsQuery = z.object({ route: z.string().min(1).max(80).optional() });

/** `GET /api/world/segments`: the island's segments with the signed-in rider's best and each one's leaderboard. */
export const SegmentsAnswer = z.object({ segments: z.array(ServedSegment) });
export type SegmentsAnswer = z.infer<typeof SegmentsAnswer>;
