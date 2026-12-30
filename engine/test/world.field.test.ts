import { describe, expect, it } from "vitest";
import { eventField } from "../src/world/field";
import { people } from "../src/world/people";

describe("an event's field", () => {
  const ride = { id: "2026-12-30-1830", kind: "groupRide" as const, fieldSize: 24, band: [2.0, 2.5] as [number, number] };

  it("is the same people for the same event and seed, from the lobby's roster", () => {
    const field = eventField(ride, 9495);
    expect(eventField(ride, 9495)).toEqual(field);
    expect(field).toHaveLength(24);
    expect(new Set(field.map((r) => r.id)).size).toBe(24);
    const roster = new Map(people().map((p) => [p.id, p]));
    for (const r of field) expect(roster.get(r.id)?.name).toBe(r.name);
  });

  it("draws another field for another event or day", () => {
    const ids = (f: { id: number }[]) => f.map((r) => r.id).join();
    expect(ids(eventField(ride, 9496))).not.toBe(ids(eventField(ride, 9495)));
    expect(ids(eventField({ ...ride, id: "2026-12-30-1900" }, 9495))).not.toBe(ids(eventField(ride, 9495)));
  });

  it("fills a group ride from riders near its band and a race from the stronger", () => {
    const mean = (f: { wattsPerKg: number }[]) => f.reduce((s, r) => s + r.wattsPerKg, 0) / f.length;
    const easy = eventField({ ...ride, band: [1.5, 2.0], fieldSize: 30 }, 9495);
    const race = eventField({ id: ride.id, kind: "race", fieldSize: 30 }, 9495);
    expect(mean(easy)).toBeLessThan(mean(race));
    expect(easy.every((r) => r.wattsPerKg >= 1.2)).toBe(true);
  });
});
