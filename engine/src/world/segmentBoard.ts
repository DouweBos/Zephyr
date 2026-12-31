// A segment's leaderboard as the server keeps it: the island's own riders ride it as online players would, the same
// for every client (spec/composites/segment-ghost.md). Each of the lobby's people has ridden a segment or not (half of
// those whose favourite route rides it, a few in a hundred of the rest), all out at their level, ±6% on the day.
import { aeolia, type World, worldRoute } from "../events/world";
import { people } from "./people";
import { allOutSeconds, segmentCourse } from "./segmentEfforts";

export interface BoardEntry {
  name: string;
  seconds: number;
  /** The signed-in rider's own best. */
  you?: boolean;
}

export const FAVOURITE_SHARE = 0.5;
export const OTHERS_SHARE = 0.04;
const SPREAD = 0.06;

/** A steady share in [0, 1) for `id` on `segment`, salted. */
function roll(id: number, segment: string, salt: number): number {
  let h = (2166136261 ^ salt) >>> 0;
  for (const c of `${segment}:${id}`) h = Math.imul(h ^ c.charCodeAt(0), 16777619) >>> 0;
  h = Math.imul(h ^ (h >>> 15), 2246822507) >>> 0;
  h = Math.imul(h ^ (h >>> 13), 3266489909) >>> 0;
  return ((h ^ (h >>> 16)) >>> 0) / 4294967296;
}

const boards = new Map<string, BoardEntry[]>();

/** The island's riders who've ridden `segmentID`, fastest first; empty for a segment no route rides. */
export function islandBoard(segmentID: string, world: World = aeolia): BoardEntry[] {
  const key = world === aeolia ? segmentID : "";
  const held = key ? boards.get(key) : undefined;
  if (held) return held;
  const course = segmentCourse(segmentID, world);
  if (!course) return [];
  const entries: BoardEntry[] = [];
  for (const p of people()) {
    const favourite = worldRoute(world, p.routeID)?.segments.some((s) => s.id === segmentID) ?? false;
    if (roll(p.id, segmentID, 1) >= (favourite ? FAVOURITE_SHARE : OTHERS_SHARE)) continue;
    const day = 1 + SPREAD * (2 * roll(p.id, segmentID, 2) - 1);
    entries.push({ name: p.name, seconds: Math.round(allOutSeconds(course, p.wattsPerKg * p.kg * day, p.kg) * 100) / 100 });
  }
  entries.sort((a, b) => a.seconds - b.seconds);
  if (key) boards.set(key, entries);
  return entries;
}
