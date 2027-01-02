// The Garage's frames, wheels, stages and drops (spec/engine/equipment.md).
import { describe, expect, it } from "vitest";
import {
  type Activity,
  dropBalance,
  equipment,
  equipmentMoment,
  frameKilometres,
  garageShop,
  type Purchase,
  purchaseRefusal,
  rideDrops,
  STANDARD_FRAME,
  STANDARD_WHEELS,
  stageFor,
  stars,
} from "../src/index";

const DAY = 86_400_000;
const t0 = Date.parse("2026-12-01T18:00:00Z");

function ride(id: string, at: number, km: number, climbM = 0, extra: Partial<Activity> = {}): Activity {
  return {
    id,
    source: "zephyr",
    name: "Ride",
    sport: "virtualRide",
    startDate: new Date(at).toISOString(),
    durationSec: 3600,
    distanceM: km * 1000,
    elevationM: climbM,
    laps: [],
    ...extra,
  };
}

describe("Equipment", () => {
  it("theStandardBikeIsTheOldOneAndFree", () => {
    const shop = garageShop([], [], t0);
    const frame = shop.items.find((i) => i.id === STANDARD_FRAME)!;
    const wheels = shop.items.find((i) => i.id === STANDARD_WHEELS)!;
    expect([frame.owned, wheels.owned, frame.price, wheels.price]).toEqual([true, true, 0, 0]);
    expect(frame.cdaDelta! + wheels.cdaDelta!).toBe(0);
    expect(frame.kg! + wheels.kg!).toBeCloseTo(8.0, 6);
    expect(shop.items.filter((i) => !i.owned).every((i) => i.price > 0)).toBe(true);
    expect(shop.drops).toEqual({ balance: 0, earned: 0, spent: 0 });
  });

  it("starsFollowTheNumbersInHalfStars", () => {
    expect(stars(0.004, [0.004, -0.012])).toBe(1);
    expect(stars(-0.012, [0.004, -0.012])).toBe(5);
    expect(stars(-0.004, [0.004, -0.012])).toBe(3);
    expect(stars(9, [7.0, 5.6])).toBe(1);
    const shop = garageShop([], [], t0);
    const of = (id: string) => shop.items.find((i) => i.id === id)!;
    expect([of("allround").aeroStars, of("allround").weightStars]).toEqual([2, 2.5]);
    expect([of("ascent").aeroStars, of("ascent").weightStars]).toEqual([1.5, 4.5]);
    expect([of("gale").aeroStars, of("gale").weightStars]).toEqual([4, 1.5]);
    expect([of("deep80").aeroStars, of("climb30").weightStars]).toEqual([5, 4.5]);
    for (const item of shop.items) {
      if (item.slot === "kit") continue;
      expect((item.aeroStars! * 2) % 1).toBe(0);
      expect(item.aeroStars).toBeGreaterThanOrEqual(1);
      expect(item.weightStars).toBeLessThanOrEqual(5);
    }
  });

  it("theGravelFrameIsSoldWithItsTyres", () => {
    const shop = garageShop([], [], t0);
    const gravel = shop.items.find((i) => i.id === "gravel")!;
    expect([gravel.slot, gravel.kind, gravel.model, gravel.tyres, gravel.owned]).toEqual(["frame", "Gravel", "3", "gravel", false]);
    expect([gravel.price, gravel.level, gravel.cdaDelta, gravel.kg]).toEqual([20_000, 3, 0.02, 7.6]);
    // Slower and heavier than any road frame: its stars sit at the bottom of both ranges.
    expect([gravel.aeroStars, gravel.weightStars]).toEqual([1, 1]);
    expect(shop.items.filter((i) => i.id !== "gravel").every((i) => i.tyres === undefined)).toBe(true);
  });

  it("dropsComeFromZephyrRidesDistanceAndClimbingLessSpending", () => {
    const rides = [ride("a", t0, 30, 300), ride("b", t0 + DAY, 10, 0, { source: "strava", sport: "ride" })];
    expect(rideDrops(rides[0]!)).toBe(30 * 20 + 300 * 2);
    expect(rideDrops(rides[1]!)).toBe(0);
    expect(dropBalance(rides, [{ item: "kit.hoops", price: 1000, at: t0 + DAY }])).toEqual({ balance: 200, earned: 1200, spent: 1000 });
  });

  it("stagesFollowTheKilometresRiddenOnThatFrame", () => {
    const ladder = equipment("gale")!.stages!;
    expect(stageFor(ladder, 0)).toEqual({ number: 1, of: 5, km: 0, nextKm: 50, next: "−0.001 m² CdA" });
    expect(stageFor(ladder, 212.7)).toMatchObject({ number: 3, km: 212, nextKm: 300 });
    expect(stageFor(ladder, 500)).toEqual({ number: 5, of: 5, km: 500 });
    expect(stageFor(equipment("ascent")!.stages!, 60).next).toBe("−0.06 kg");
    const bought: Purchase[] = [{ item: "gale", price: 40_000, at: t0 - DAY }];
    const rides = [ride("a", t0, 300, 0, { bike: { frame: "gale", wheels: "carbon50" } }), ride("b", t0 + DAY, 250, 0, { bike: { frame: "gale", wheels: "deep80" } })];
    const gale = garageShop(rides, bought, t0 + 2 * DAY).items.find((i) => i.id === "gale")!;
    expect(gale.stage).toMatchObject({ number: 5, of: 5 });
    expect(gale.cdaDelta).toBe(-0.012);
    expect(gale.aeroStars).toBe(5);
    const ascent = garageShop([ride("c", t0, 600, 0, { bike: { frame: "ascent", wheels: "climb30" } })], [{ item: "ascent", price: 30_000, at: 0 }], t0 + DAY);
    expect(ascent.items.find((i) => i.id === "ascent")!.kg).toBe(5.61);
  });

  it("onlyFramesOwnedAtTheRidesStartGatherKilometres", () => {
    const bought: Purchase[] = [{ item: "ascent", price: 30_000, at: t0 + DAY }];
    const rides = [
      ride("before", t0, 80, 0, { bike: { frame: "ascent", wheels: "carbon50" } }),
      ride("after", t0 + 2 * DAY, 40, 0, { bike: { frame: "ascent", wheels: "carbon50" } }),
      ride("std", t0, 20, 0, { bike: { frame: "allround", wheels: "carbon50" } }),
      ride("outside", t0, 90, 0, { source: "garmin", sport: "ride", bike: { frame: "allround", wheels: "carbon50" } }),
    ];
    const km = frameKilometres(rides, bought);
    expect(km.get("ascent")).toBe(40);
    expect(km.get("allround")).toBe(20);
    expect(km.get("gale")).toBeUndefined();
  });

  it("aRideMomentCarriesItsDropsAndANewStage", () => {
    const bought: Purchase[] = [{ item: "gale", price: 40_000, at: 0 }];
    const first = ride("a", t0, 40, 0, { bike: { frame: "gale", wheels: "carbon50" } });
    const second = ride("b", t0 + DAY, 20, 150, { bike: { frame: "gale", wheels: "carbon50" } });
    const before = garageShop([first], bought, t0 + DAY);
    const after = garageShop([first, second], bought, t0 + DAY);
    expect(equipmentMoment(before, after, second)).toEqual({
      drops: 20 * 20 + 150 * 2,
      stages: [{ title: "Gale: stage 2/5", symbol: "wrench.and.screwdriver.fill" }],
    });
    expect(equipmentMoment(after, after, second).stages).toEqual([]);
  });

  it("refusesWhatTheRiderCantBuy", () => {
    const shop = garageShop([ride("a", t0, 1000, 2000)], [], t0 + DAY);
    expect(shop.drops.balance).toBe(24_000);
    expect(purchaseRefusal(shop, "climb30", 4)).toBeUndefined();
    expect(purchaseRefusal(shop, "climb30", 3)).toBe("Climb 30 opens at level 4.");
    expect(purchaseRefusal(shop, "deep80", 9)).toBe("Deep 80 needs 1000 more drops.");
    expect(purchaseRefusal(shop, "carbon50", 9)).toBe("Carbon 50 is already yours.");
    expect(purchaseRefusal(shop, "nope", 9)).toBe("There's no such item in the Garage.");
  });
});
