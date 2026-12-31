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

/** One of the island's segments as the ride wants it. */
export const ServedSegment = z.object({
  segmentID: z.string(),
  best: SegmentBest.nullable(),
});
export type ServedSegment = z.infer<typeof ServedSegment>;

/** `GET /api/world/segments`: every segment with a best of the signed-in rider's. */
export const SegmentsAnswer = z.object({ segments: z.array(ServedSegment) });
export type SegmentsAnswer = z.infer<typeof SegmentsAnswer>;
