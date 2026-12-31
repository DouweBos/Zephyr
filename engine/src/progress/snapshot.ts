// What `GET /api/achievements` adds to a progression: the Garage's locks and the ride snapshot a ride's live progress is
// read off, so a device holds none of the rules (spec/engine/progression.md, The server awards all of it).
import type { Instant } from "../core/calendar";
import type { EngineContext } from "../core/context";
import { type Activity, isRideSport } from "../core/models";
import { aeolia, type World } from "../events/world";
import { EVEREST_M } from "./achievements";
import {
  GARAGE_SCHEDULE,
  garageCount,
  type GarageItem,
  garageItemSymbol,
  garageItemTitle,
  nextGarageUnlock,
} from "./garage";
import { garageShop, type GarageShop, type Purchase } from "./equipment";
import { LEVEL_MAXIMUM, levelThreshold } from "./level";
import { type EarnedItem, type Progression, progressionBadge, ROUTE_COMPLETION_SHARE } from "./progression";
import { XP_DAILY_MINUTES_CAP, XP_PER_MINUTE } from "./xp";

/** What the Garage locks at the rider's level, by item key (`paint.yellow`, `tanWalls`), and what's next. */
export interface GarageProgress {
  unlocked: number;
  total: number;
  locked: { key: string; level: number }[];
  next?: { level: number; title: string; symbol: string };
  /** The drop balance and the shop's frames, wheels and kit (spec/engine/equipment.md). */
  shop?: GarageShop;
}

/** Everything a ride needs to say what it earns as it goes, against the server's thresholds. */
export interface RideProgressSnapshot {
  /** The rider's day (`YYYY-MM-DD`) the minutes left refer to. */
  day: string;
  xp: number;
  xpPerMinute: number;
  dailyMinutesCap: number;
  /** Minutes still earning XP on `day`. */
  minutesLeftToday: number;
  /** Each level above the rider's, with the XP that reaches it and what it unlocks. */
  levels: { number: number; xp: number; unlock?: EarnedItem }[];
  /** Each route's badge distance, a lap less the completion slack. */
  routes: { id: string; name: string; badgeM: number; earned: boolean }[];
  climbs: { segmentID: string; name: string; earned: boolean }[];
  everest: { count: number; nextInM: number; everyM: number };
}

export interface ProgressionAnswer extends Progression {
  garage: GarageProgress;
  ride: RideProgressSnapshot;
}

/** A Garage item's key, as the apps name it: its kind and case (`lens.fire`). */
export function garageItemKey(item: GarageItem): string {
  switch (item.kind) {
    case "paint":
      return `paint.${item.paint}`;
    case "design":
      return `design.${item.design}`;
    case "sponsor":
      return `sponsor.${item.sponsor}`;
    case "lens":
      return `lens.${item.lens}`;
    case "rims":
      return `rims.${item.rims}`;
    case "tanWalls":
      return "tanWalls";
  }
}

const earnedItem = (item: GarageItem): EarnedItem => ({ title: garageItemTitle(item), symbol: garageItemSymbol(item) });

export function garageProgress(level: number): GarageProgress {
  const count = garageCount(level);
  const next = nextGarageUnlock(level);
  const answer: GarageProgress = {
    ...count,
    locked: GARAGE_SCHEDULE.filter((e) => e.level > level).map((e) => ({ key: garageItemKey(e.item), level: e.level })),
  };
  if (next) answer.next = { level: next.level, ...earnedItem(next.item) };
  return answer;
}

export function rideProgressSnapshot(
  ctx: EngineContext,
  p: Progression,
  activities: readonly Activity[],
  now: Instant,
  world: World = aeolia,
): RideProgressSnapshot {
  const day = ctx.cal.day(now);
  const minutesToday = activities
    .filter((a) => (isRideSport(a.sport) || a.sport === "strength") && Date.parse(a.startDate) <= Date.parse(now) && ctx.cal.day(a.startDate) === day)
    .reduce((sum, a) => sum + Math.trunc((a.movingSec ?? a.durationSec) / 60), 0);
  const levels: RideProgressSnapshot["levels"] = [];
  for (let n = p.level.number + 1; n <= LEVEL_MAXIMUM; n++) {
    const unlock = GARAGE_SCHEDULE.find((e) => e.level === n);
    levels.push(unlock ? { number: n, xp: levelThreshold(n), unlock: earnedItem(unlock.item) } : { number: n, xp: levelThreshold(n) });
  }
  const achievement = (id: string) => p.achievements.find((a) => a.id === id);
  const everest = achievement("everest");
  const toward = (everest?.progress ?? 0) * EVEREST_M;
  return {
    day,
    xp: p.level.xp,
    xpPerMinute: XP_PER_MINUTE,
    dailyMinutesCap: XP_DAILY_MINUTES_CAP,
    minutesLeftToday: Math.max(0, XP_DAILY_MINUTES_CAP - minutesToday),
    levels,
    routes: world.routes.map((r) => ({
      id: r.id,
      name: r.name,
      badgeM: r.lengthM * ROUTE_COMPLETION_SHARE,
      earned: (progressionBadge(p, r.id)?.completions.length ?? 0) > 0,
    })),
    climbs: world.climbs.map((c) => ({
      segmentID: c.segmentID,
      name: c.name,
      earned: (achievement(`summit-${c.segmentID}`)?.earned.length ?? 0) > 0,
    })),
    everest: { count: everest?.earned.length ?? 0, nextInM: EVEREST_M - toward, everyM: EVEREST_M },
  };
}

export function progressionAnswer(
  ctx: EngineContext,
  p: Progression,
  activities: readonly Activity[],
  now: Instant,
  world: World = aeolia,
  purchases: readonly Purchase[] = [],
): ProgressionAnswer {
  const garage = { ...garageProgress(p.level.number), shop: garageShop(activities, purchases, Date.parse(now)) };
  return { ...p, garage, ride: rideProgressSnapshot(ctx, p, activities, now, world) };
}
