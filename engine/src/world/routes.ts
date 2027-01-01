// The routes the world's riders ride, and what draws riders to each: every one of Aeolia's, so whichever you ride
// someone else is riding it. The ride engine keeps the same table (sim::world_riders::lobby::RIDDEN).

export type RiddenStyle = "flats" | "coast" | "hills" | "alpine" | "classic";

export interface Ridden {
  id: string;
  style: RiddenStyle;
  /** Its length in whole kilometres. */
  km: number;
  /**
   * Its share, in thousandths, of riders spread evenly over the island's roads: most for the routes whose roads no
   * other route rides (the classic climbs, the far isles), least for the polder's shared ones.
   */
  even: number;
}

const r = (id: string, style: RiddenStyle, km: number, even: number): Ridden => ({ id, style, km, even });

export const RIDDEN: Ridden[] = [
  r("polder-ring", "flats", 14, 9),
  r("polder-loop", "flats", 19, 9),
  r("windmill-run", "flats", 28, 9),
  r("dyke-and-saltpans", "flats", 25, 9),
  r("saltpans-and-sluices", "flats", 25, 9),
  r("mills-and-marsh", "flats", 39, 9),
  r("newland-ring", "flats", 21, 32),
  r("outer-dyke", "flats", 25, 26),
  r("harbour-crit", "coast", 4, 9),
  r("harbour-loop", "coast", 20, 17),
  r("cliffs-and-vines", "coast", 18, 15),
  r("lighthouse-loop", "coast", 32, 34),
  r("north-coast", "coast", 24, 21),
  r("two-bays", "coast", 52, 9),
  r("polder-classic", "coast", 29, 34),
  r("tern-isle", "coast", 36, 85),
  r("beech-hills", "hills", 24, 34),
  r("ridgeway", "hills", 21, 9),
  r("valley-circuit", "hills", 36, 9),
  r("bergrade-loop", "hills", 13, 60),
  r("heuvelland-classic", "hills", 49, 70),
  r("pinewood-gravel", "hills", 24, 15),
  r("beacon-loop", "hills", 14, 20),
  r("chapel-circuit", "hills", 20, 30),
  r("vineyard-lanes", "hills", 21, 9),
  r("three-walls", "hills", 41, 9),
  r("old-isle", "hills", 32, 37),
  r("isle-circuit", "hills", 53, 43),
  r("gull-head", "hills", 21, 27),
  r("col-du-vent", "alpine", 33, 12),
  r("high-passes", "alpine", 27, 47),
  r("the-long-road", "alpine", 27, 24),
  r("island-tour", "alpine", 73, 45),
  r("grand-tour", "hills", 84, 86),
  r("tour-of-aeolia", "alpine", 94, 9),
  r("market-to-the-alpe", "alpine", 34, 12),
  r("ventoux-bedoin", "classic", 22, 72),
  r("alpe-dhuez", "classic", 14, 54),
  r("stelvio-prato", "classic", 26, 81),
  r("koppenberg", "classic", 3, 22),
];

/** A loop round the island, ridden either way; a classic climb is up and back already. */
export const reversible = (route: Ridden): boolean => route.style !== "classic";

/**
 * How much riders want `route` at `hour`: the flat and coastal roads most, the climbs least; short rides at lunch
 * and at night, longer ones in the morning and the evening.
 */
export function popularity(route: Ridden, hour: number): number {
  const style = route.style === "flats" || route.style === "coast" ? 1 : route.style === "hills" ? 0.8 : route.style === "alpine" ? 0.55 : 0.4;
  const likedKm = hour >= 6 && hour < 11 ? 35 : hour >= 11 && hour < 14 ? 20 : hour >= 14 && hour < 21 ? 30 : 20;
  const off = (route.km - likedKm) / 20;
  return style / (1 + off * off);
}
