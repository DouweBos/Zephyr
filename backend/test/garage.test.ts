import { GarageBuyAnswer, GarageShop } from "@zephyr/api";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeService, type Service } from "./helpers";

// The Garage's shop on the server (spec/engine/equipment.md).
const NOW = new Date("2027-01-08T07:30:00Z");
const ONBOARDING = { profile: { name: "Sam", focus: "allRound", weeklyHours: 8 }, timeZone: "Europe/Amsterdam" };

async function onboarded(svc: Service) {
  const token = svc.token("user_1");
  await svc.call("POST", "/api/onboarding", { token, body: ONBOARDING });
  return token;
}

/** A Zephyr Ride ride from a device: an hour at 250 W, with its distance, climbing and the bike it claims. */
function ride(id: string, km: number, climbM: number, bike?: { frame: string; wheels: string }, start = "2027-01-07T17:00:00Z") {
  const power = Array.from({ length: 3600 }, () => 250);
  return {
    id, source: "zephyr", name: "Polder ring", sport: "virtualRide", startDate: start, durationSec: 3600, laps: [],
    distanceM: km * 1000, elevationM: climbM, streams: { time: power.map((_, i) => i), power }, ...(bike ? { bike } : {}),
  };
}

const shopOf = async (svc: Service, token: string) => GarageShop.parse((await svc.call("GET", "/api/achievements", { token })).json.garage.shop);

describe("the garage's shop", () => {
  beforeEach(() => {
    vi.useFakeTimers({ toFake: ["Date"] });
    vi.setSystemTime(NOW);
  });
  afterEach(() => vi.useRealTimers());

  it("buys an item with enough drops and the level", async () => {
    const svc = makeService();
    const token = await onboarded(svc);
    expect((await shopOf(svc, token)).drops.balance).toBe(0);
    const put = await svc.call("PUT", "/api/activities/zephyr-long", { token, body: { activity: ride("zephyr-long", 400, 2000) } });
    expect(put.status).toBe(200);
    expect(put.json.progress.drops).toBe(400 * 20 + 2000 * 2);
    expect((await shopOf(svc, token)).drops.balance).toBe(12_000);
    const buy = await svc.call("POST", "/api/garage/buy", { token, body: { item: "kit.hoops" } });
    expect(buy.status).toBe(200);
    const { shop } = GarageBuyAnswer.parse(buy.json);
    expect(shop.drops).toEqual({ balance: 0, earned: 12_000, spent: 12_000 });
    expect(shop.items.find((i) => i.id === "kit.hoops")!.owned).toBe(true);
    expect(await shopOf(svc, token)).toEqual(shop);
  }, 30_000);

  it("refuses an item below its level, without the drops or bought before", async () => {
    const svc = makeService();
    const token = await onboarded(svc);
    await svc.call("PUT", "/api/activities/zephyr-long", { token, body: { activity: ride("zephyr-long", 400, 2000) } });
    const buy = (item: string) => svc.call("POST", "/api/garage/buy", { token, body: { item } });
    expect((await buy("climb30")).json).toEqual({ error: "conflict", reason: "Climb 30 opens at level 4." });
    expect((await buy("kit.hoops")).status).toBe(200);
    const again = await buy("kit.hoops");
    expect(again.status).toBe(409);
    expect(again.json.reason).toBe("Hoops is already yours.");
    expect((await buy("kit.split")).json.reason).toBe("Split needs 15000 more drops.");
    expect((await buy("rocket")).json.reason).toBe("There's no such item in the Garage.");
    expect((await svc.call("POST", "/api/garage/buy", { token, body: { thing: 1 } })).status).toBe(400);
    expect((await svc.call("POST", "/api/garage/buy", { body: { item: "kit.hoops" } })).status).toBe(401);
  }, 30_000);

  it("keeps a ride's bike only when the rider owned it", async () => {
    const svc = makeService();
    const token = await onboarded(svc);
    const owned = await svc.call("PUT", "/api/activities/zephyr-a", { token, body: { activity: ride("zephyr-a", 40, 0, { frame: "allround", wheels: "alloy30" }) } });
    expect(owned.json.activity.bike).toEqual({ frame: "allround", wheels: "alloy30" });
    const forged = await svc.call("PUT", "/api/activities/zephyr-b", {
      token,
      body: { activity: ride("zephyr-b", 60, 0, { frame: "gale", wheels: "carbon50" }, "2027-01-06T17:00:00Z") },
    });
    expect(forged.json.activity.bike).toBeUndefined();
    const shop = await shopOf(svc, token);
    expect(shop.items.find((i) => i.id === "gale")!.stage).toMatchObject({ number: 1, km: 0 });
    expect(shop.drops.earned).toBe(100 * 20);
  }, 30_000);
});
