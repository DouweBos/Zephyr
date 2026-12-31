// Which level unlocks each Garage choice (GarageUnlocks.swift). Looks only: a level never makes anyone faster.

export type Paint = "salmon" | "lilac" | "mint" | "sky" | "sand" | "navy" | "white" | "black" | "red" | "yellow" | "green" | "orange";
export type KitDesign = "sidePanels" | "sash" | "chestHoop" | "halftone" | "chevron" | "yoke" | "hoops" | "split";
export type Sponsor = "polderwind" | "klimmer" | "noordkaap" | "dijkzicht";
export type Lens = "smoke" | "blue" | "fire" | "gold" | "violet";
export type Rims = "shallow" | "mid" | "deep";

/** RiderLook's cases by name; Swift encodes them as their Int raw values, the index in each list. */
export const PAINTS: readonly Paint[] = ["salmon", "lilac", "mint", "sky", "sand", "navy", "white", "black", "red", "yellow", "green", "orange"];
export const KIT_DESIGNS: readonly KitDesign[] = ["sidePanels", "sash", "chestHoop", "halftone", "chevron", "yoke", "hoops", "split"];
export const SPONSORS: readonly Sponsor[] = ["polderwind", "klimmer", "noordkaap", "dijkzicht"];
export const LENSES: readonly Lens[] = ["smoke", "blue", "fire", "gold", "violet"];
export const RIMS: readonly Rims[] = ["shallow", "mid", "deep"];

const KIT_TITLES: Record<KitDesign, string> = {
  sidePanels: "Side panels",
  sash: "Sash",
  chestHoop: "Chest hoop",
  halftone: "Halftone",
  chevron: "Chevron",
  yoke: "Yoke",
  hoops: "Hoops",
  split: "Split",
};
const LENS_TITLES: Record<Lens, string> = {
  smoke: "Smoke",
  blue: "Blue mirror",
  fire: "Fire mirror",
  gold: "Gold mirror",
  violet: "Violet mirror",
};
const RIM_MM: Record<Rims, number> = { shallow: 30, mid: 50, deep: 80 };
const capitalized = (s: string): string => s.charAt(0).toUpperCase() + s.slice(1);

export type GarageItem =
  | { kind: "paint"; paint: Paint }
  | { kind: "design"; design: KitDesign }
  | { kind: "sponsor"; sponsor: Sponsor }
  | { kind: "lens"; lens: Lens }
  | { kind: "rims"; rims: Rims }
  | { kind: "tanWalls" };

export function garageItemTitle(item: GarageItem): string {
  switch (item.kind) {
    case "paint":
      return `${capitalized(item.paint)} paint`;
    case "design":
      return `${KIT_TITLES[item.design]} kit`;
    case "sponsor":
      return `${capitalized(item.sponsor)} sponsor`;
    case "lens":
      return `${LENS_TITLES[item.lens]} lenses`;
    case "rims":
      return `${RIM_MM[item.rims]} mm rims`;
    case "tanWalls":
      return "Tan walls";
  }
}

export function garageItemSymbol(item: GarageItem): string {
  switch (item.kind) {
    case "paint":
      return "paintpalette.fill";
    case "design":
    case "sponsor":
      return "tshirt.fill";
    case "lens":
      return "eyeglasses";
    case "rims":
    case "tanWalls":
      return "bicycle";
  }
}

export const sameGarageItem = (a: GarageItem, b: GarageItem): boolean => JSON.stringify(a) === JSON.stringify(b);

const paint = (p: Paint): GarageItem => ({ kind: "paint", paint: p });
const design = (d: KitDesign): GarageItem => ({ kind: "design", design: d });
const sponsor = (s: Sponsor): GarageItem => ({ kind: "sponsor", sponsor: s });
const lens = (l: Lens): GarageItem => ({ kind: "lens", lens: l });

/** Everything not listed here is there from level 1. */
export const GARAGE_SCHEDULE: readonly { level: number; item: GarageItem }[] = [
  { level: 2, item: design("sash") },
  { level: 3, item: paint("yellow") },
  { level: 4, item: lens("fire") },
  { level: 5, item: { kind: "rims", rims: "deep" } },
  { level: 6, item: paint("orange") },
  { level: 7, item: sponsor("klimmer") },
  { level: 8, item: design("chestHoop") },
  { level: 9, item: paint("green") },
  { level: 10, item: { kind: "tanWalls" } },
  { level: 11, item: lens("gold") },
  { level: 12, item: sponsor("noordkaap") },
  { level: 13, item: paint("sand") },
  { level: 14, item: design("halftone") },
  { level: 16, item: paint("lilac") },
  { level: 18, item: lens("violet") },
  { level: 20, item: sponsor("dijkzicht") },
  { level: 23, item: design("chevron") },
  { level: 26, item: paint("salmon") },
  { level: 30, item: design("yoke") },
];

export function garageLevel(item: GarageItem): number {
  return GARAGE_SCHEDULE.find((e) => sameGarageItem(e.item, item))?.level ?? 1;
}

export const isGarageUnlocked = (item: GarageItem, level: number): boolean => garageLevel(item) <= level;

/** What reaching `level` from `previous` unlocked, in order. */
export function garageUnlocked(previous: number, level: number): GarageItem[] {
  return GARAGE_SCHEDULE.filter((e) => e.level > previous && e.level <= level).map((e) => e.item);
}

export function nextGarageUnlock(level: number): { level: number; item: GarageItem } | undefined {
  return GARAGE_SCHEDULE.find((e) => e.level > level);
}

export function garageCount(level: number): { unlocked: number; total: number } {
  return { unlocked: GARAGE_SCHEDULE.filter((e) => e.level <= level).length, total: GARAGE_SCHEDULE.length };
}
