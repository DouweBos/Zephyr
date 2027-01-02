// The Garage's frames, wheels and shop kit: each bike part's drag and mass for the ride's physics, the stages a frame
// earns from kilometres ridden on it, and drops earned by riding to buy them (spec/engine/equipment.md). Every value is
// unreviewed; the standard bike (Allround on Carbon 50s) is the ride engine's old 8 kg, 0.32 m² one.
import type { Activity } from "../core/models";
import type { EarnedItem } from "./progression";

export type EquipmentSlot = "frame" | "wheels" | "kit";

/** A staged frame's ladder: kilometres on that frame for stages 2 onward, and what each later stage takes off. */
export interface StageLadder {
  km: readonly number[];
  kgEach?: number;
  cdaEach?: number;
}

export interface EquipmentSpec {
  id: string;
  slot: EquipmentSlot;
  name: string;
  /** "Climbing", "Aero", "All-round" or, for kit, "Kit design". */
  kind: string;
  /** What the world draws: a frame model (0 Allround, 1 Ascent, 2 Gale, 3 Gravel), a wheelset's rims, a kit's design key. */
  model: string;
  /** A frame's tyres: the gravel frame's wide ones roll easier on gravel and harder on asphalt; absent: road tyres. */
  tyres?: "road" | "gravel";
  /** Drag area against the standard bike, m², and mass, kg; kit has neither. */
  cdaDelta?: number;
  kg?: number;
  /** Drops to buy; 0 is free and owned from the start. */
  price: number;
  level: number;
  stages?: StageLadder;
}

export const STAGE_KM: readonly number[] = [50, 150, 300, 500];

export const EQUIPMENT: readonly EquipmentSpec[] = [
  { id: "allround", slot: "frame", name: "Allround", kind: "All-round", model: "0", cdaDelta: 0, kg: 6.5, price: 0, level: 1 },
  {
    id: "ascent", slot: "frame", name: "Ascent", kind: "Climbing", model: "1", cdaDelta: 0.002, kg: 5.85, price: 30_000, level: 6,
    stages: { km: STAGE_KM, kgEach: 0.06 },
  },
  {
    id: "gale", slot: "frame", name: "Gale", kind: "Aero", model: "2", cdaDelta: -0.008, kg: 6.9, price: 40_000, level: 10,
    stages: { km: STAGE_KM, cdaEach: 0.001 },
  },
  // The ride engine's Tyres::Gravel Crr (spec/engine/ride-simulation.md); 40 mm tyres and a taller front add drag.
  {
    id: "gravel", slot: "frame", name: "Gravel", kind: "Gravel", model: "3", cdaDelta: 0.02, kg: 7.6, tyres: "gravel", price: 20_000, level: 3,
  },
  { id: "alloy30", slot: "wheels", name: "Alloy 30", kind: "Training", model: "shallow", cdaDelta: 0.003, kg: 1.85, price: 0, level: 1 },
  { id: "carbon50", slot: "wheels", name: "Carbon 50", kind: "All-round", model: "mid", cdaDelta: 0, kg: 1.5, price: 0, level: 1 },
  { id: "climb30", slot: "wheels", name: "Climb 30", kind: "Climbing", model: "shallow", cdaDelta: 0.002, kg: 1.25, price: 18_000, level: 4 },
  { id: "deep80", slot: "wheels", name: "Deep 80", kind: "Aero", model: "deep", cdaDelta: -0.006, kg: 1.7, price: 25_000, level: 5 },
  { id: "kit.hoops", slot: "kit", name: "Hoops", kind: "Kit design", model: "design.hoops", price: 12_000, level: 1 },
  { id: "kit.split", slot: "kit", name: "Split", kind: "Kit design", model: "design.split", price: 15_000, level: 1 },
];

export const STANDARD_FRAME = "allround";
export const STANDARD_WHEELS = "carbon50";
export const DROPS_PER_KM = 20;
export const DROPS_PER_METRE_CLIMBED = 2;

const STAR_RANGES: Record<"frame" | "wheels", { cda: [number, number]; kg: [number, number] }> = {
  frame: { cda: [0.004, -0.012], kg: [7.0, 5.6] },
  wheels: { cda: [0.003, -0.006], kg: [1.9, 1.2] },
};

export const equipment = (id: string): EquipmentSpec | undefined => EQUIPMENT.find((e) => e.id === id);

/** One to five stars in halves, along a range from its one-star end to its five-star end. */
export function stars(value: number, [one, five]: [number, number]): number {
  const t = Math.min(1, Math.max(0, (value - one) / (five - one)));
  return Math.round((1 + 4 * t) * 2) / 2;
}

/** A Zephyr Ride ride's drops: its distance and climbing as the server holds them. Other services' rides earn none. */
export function rideDrops(a: Activity): number {
  if (a.source !== "zephyr" || a.sport === "strength") return 0;
  return Math.round(((a.distanceM ?? 0) / 1000) * DROPS_PER_KM + (a.elevationM ?? 0) * DROPS_PER_METRE_CLIMBED);
}

export interface Purchase {
  item: string;
  price: number;
  /** Epoch milliseconds. */
  at: number;
}

/** Whether the rider owned `id` at `at` (ms): free items always, bought ones from their purchase. */
export function ownedAt(id: string, purchases: readonly Purchase[], at: number): boolean {
  const spec = equipment(id);
  if (!spec) return false;
  return spec.price === 0 || purchases.some((p) => p.item === id && p.at <= at);
}

/** A ride's frame and wheels, as the device claims them. */
export interface RideBike {
  frame: string;
  wheels: string;
}

export const rideBike = (a: Activity): RideBike | undefined => a.bike;

/** Kilometres each frame has been ridden in Zephyr Ride, counting only rides on a frame owned when they started. */
export function frameKilometres(activities: readonly Activity[], purchases: readonly Purchase[]): Map<string, number> {
  const km = new Map<string, number>();
  for (const a of activities) {
    const frame = rideBike(a)?.frame;
    if (a.source !== "zephyr" || !frame || !ownedAt(frame, purchases, Date.parse(a.startDate))) continue;
    km.set(frame, (km.get(frame) ?? 0) + (a.distanceM ?? 0) / 1000);
  }
  return km;
}

export interface Stage {
  number: number;
  of: number;
  km: number;
  /** Kilometres that reach the next stage, and what it gives; absent once fully upgraded. */
  nextKm?: number;
  next?: string;
}

/** The stage `km` on a staged frame has reached, stage 1 at purchase. */
export function stageFor(ladder: StageLadder, km: number): Stage {
  const reached = ladder.km.filter((k) => km >= k).length;
  const stage: Stage = { number: 1 + reached, of: 1 + ladder.km.length, km: Math.floor(km) };
  if (reached < ladder.km.length) {
    stage.nextKm = ladder.km[reached]!;
    stage.next = stageGain(ladder);
  }
  return stage;
}

const stageGain = (ladder: StageLadder): string =>
  ladder.kgEach !== undefined ? `−${ladder.kgEach.toFixed(2)} kg` : `−${(ladder.cdaEach ?? 0).toFixed(3)} m² CdA`;

/** An item's drag and mass at a stage: each stage past the first takes its gain off. */
export function stagedNumbers(spec: EquipmentSpec, stage: number): { cdaDelta: number; kg: number } {
  const past = Math.max(0, stage - 1);
  const cdaDelta = (spec.cdaDelta ?? 0) - past * (spec.stages?.cdaEach ?? 0);
  const kg = (spec.kg ?? 0) - past * (spec.stages?.kgEach ?? 0);
  return { cdaDelta: Math.round(cdaDelta * 10_000) / 10_000, kg: Math.round(kg * 100) / 100 };
}

/** One item of the shop as the Garage shows it. */
export interface ShopItem {
  id: string;
  slot: EquipmentSlot;
  name: string;
  kind: string;
  model: string;
  tyres?: "road" | "gravel";
  cdaDelta?: number;
  kg?: number;
  aeroStars?: number;
  weightStars?: number;
  price: number;
  level: number;
  owned: boolean;
  stage?: Stage;
}

export interface DropBalance {
  balance: number;
  earned: number;
  spent: number;
}

export interface GarageShop {
  drops: DropBalance;
  items: ShopItem[];
}

export function dropBalance(activities: readonly Activity[], purchases: readonly Purchase[]): DropBalance {
  const earned = activities.reduce((sum, a) => sum + rideDrops(a), 0);
  const spent = purchases.reduce((sum, p) => sum + p.price, 0);
  return { balance: earned - spent, earned, spent };
}

/** The shop at `now` (ms): every item with its numbers at the stage reached, its stars, and whether it's owned. */
export function garageShop(activities: readonly Activity[], purchases: readonly Purchase[], now: number): GarageShop {
  const km = frameKilometres(activities, purchases);
  const items = EQUIPMENT.map((spec): ShopItem => {
    const owned = ownedAt(spec.id, purchases, now);
    const item: ShopItem = { id: spec.id, slot: spec.slot, name: spec.name, kind: spec.kind, model: spec.model, price: spec.price, level: spec.level, owned };
    if (spec.tyres) item.tyres = spec.tyres;
    if (spec.slot === "kit") return item;
    const stage = spec.stages && owned ? stageFor(spec.stages, km.get(spec.id) ?? 0) : undefined;
    const numbers = stagedNumbers(spec, stage?.number ?? 1);
    const range = STAR_RANGES[spec.slot];
    Object.assign(item, { ...numbers, aeroStars: stars(numbers.cdaDelta, range.cda), weightStars: stars(numbers.kg, range.kg) });
    if (spec.stages) item.stage = stage ?? stageFor(spec.stages, 0);
    return item;
  });
  return { drops: dropBalance(activities, purchases), items };
}

/** Why a purchase can't go through, or undefined when it can. */
export function purchaseRefusal(shop: GarageShop, id: string, level: number): string | undefined {
  const item = shop.items.find((i) => i.id === id);
  if (!item) return "There's no such item in the Garage.";
  if (item.owned) return `${item.name} is already yours.`;
  if (level < item.level) return `${item.name} opens at level ${item.level}.`;
  if (shop.drops.balance < item.price) return `${item.name} needs ${item.price - shop.drops.balance} more drops.`;
  return undefined;
}

/** What a ride added to the Garage: its drops and any frame stage it reached. */
export interface EquipmentMoment {
  drops: number;
  stages: EarnedItem[];
}

export function equipmentMoment(before: GarageShop, after: GarageShop, ride: Activity): EquipmentMoment {
  const stages = after.items
    .filter((item) => item.stage && item.owned && item.stage.number > (before.items.find((b) => b.id === item.id)?.stage?.number ?? 1))
    .map((item) => ({ title: `${item.name}: stage ${item.stage!.number}/${item.stage!.of}`, symbol: "wrench.and.screwdriver.fill" }));
  return { drops: rideDrops(ride), stages };
}

/** The ride with its bike claim kept only when it's a Zephyr ride on a frame and wheels the rider owned as it started. */
export function keepOwnedBike(a: Activity, purchases: readonly Purchase[]): Activity {
  const bike = a.bike;
  if (!bike) return a;
  const at = Date.parse(a.startDate);
  const valid =
    a.source === "zephyr" && typeof bike.frame === "string" && typeof bike.wheels === "string" &&
    equipment(bike.frame)?.slot === "frame" && equipment(bike.wheels)?.slot === "wheels" &&
    ownedAt(bike.frame, purchases, at) && ownedAt(bike.wheels, purchases, at);
  if (valid) return { ...a, bike: { frame: bike.frame, wheels: bike.wheels } };
  const { bike: _, ...rest } = a;
  return rest as Activity;
}
