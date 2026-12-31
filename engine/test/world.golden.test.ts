// The lobby's golden: the roster and who rides at a few moments, frozen from here. The ride engine replays it
// (ride-engine sim tests/lobby_golden.rs) so its offline lobby is the backend's to the rider. `WRITE_LOBBY_GOLDEN=1`
// rewrites it, deliberately, when the lobby's rules change.
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import { FOLLOWERS, OTHERS, PACERS, RIDDEN, lobbyAt, people, reversible } from "../src/index";

const FILE = fileURLToPath(new URL("./golden/world/lobby.json", import.meta.url));
/** 2026-12-30 UTC at night, early morning, late morning, the evening rush and the last second of the day. */
const MOMENTS = [1798600620, 1798616730, 1798631200, 1798655600, 1798675199];

const golden = () => ({ people: people(), lobbies: MOMENTS.map(lobbyAt) });
const lines = (xs: unknown[]) => xs.map((x) => JSON.stringify(x)).join(",\n");
/** A record a line, so a rule's change shows as the riders it moves. */
const written = (g: ReturnType<typeof golden>) =>
  `{"people":[\n${lines(g.people)}\n],"lobbies":[\n${g.lobbies
    .map((l) => `{"at":${l.at},"riding":${l.riding},"pacers":${JSON.stringify(l.pacers)},"riders":[\n${lines(l.riders)}\n]}`)
    .join(",\n")}\n]}\n`;

describe("the lobby", () => {
  it("is the frozen golden, so the ride engine's offline lobby is the same", () => {
    const now = golden();
    if (process.env.WRITE_LOBBY_GOLDEN || !existsSync(FILE)) writeFileSync(FILE, written(now));
    expect(now).toEqual(JSON.parse(readFileSync(FILE, "utf8")));
  });

  it("is the same for everyone asking at the same moment and drifts slowly", () => {
    const a = lobbyAt(MOMENTS[3]!), b = lobbyAt(MOMENTS[3]!);
    expect(a).toEqual(b);
    const later = lobbyAt(MOMENTS[3]! + 60);
    const gone = a.riders.filter((r) => !later.riders.some((l) => l.id === r.id)).length;
    expect(gone).toBeLessThanOrEqual(a.riders.length / 40);
  });

  it("has pacers' groups of 8 to 15 and others round 300 to 420 by the hour", () => {
    for (const at of MOMENTS) {
      const lobby = lobbyAt(at);
      for (const pacer of PACERS) {
        const n = lobby.riders.filter((r) => r.leader === pacer.id).length;
        expect(n).toBeGreaterThanOrEqual(FOLLOWERS[0]);
        expect(n).toBeLessThanOrEqual(FOLLOWERS[1]);
      }
      const others = lobby.riders.filter((r) => r.leader === null || r.leader >= 1000).length;
      expect(others).toBeGreaterThan(OTHERS[0] * 0.9);
      expect(others).toBeLessThan(OTHERS[1] * 1.1);
      expect(lobby.riding).toBe(PACERS.length + lobby.riders.length);
      expect(new Set(lobby.riders.map((r) => r.id)).size).toBe(lobby.riders.length);
      expect(lobby.riders.every((r) => r.onAt <= at && at < r.offAt)).toBe(true);
    }
  });

  it("rides mostly alone, some with a friend or two", () => {
    const lobby = lobbyAt(MOMENTS[3]!);
    const free = lobby.riders.filter((r) => r.leader === null).length;
    const friends = lobby.riders.filter((r) => r.leader !== null && r.leader >= 1000).length;
    expect(friends).toBeGreaterThan(0);
    expect(friends).toBeLessThan(free / 2);
  });

  it("rides every route at any hour, the popular ones busiest, some loops the other way round", () => {
    const count = new Map<string, number>();
    for (let k = 0; k < 24; k++) {
      const lobby = lobbyAt(MOMENTS[0]! + k * 3600);
      const here = new Set(lobby.riders.map((r) => r.routeID));
      // Nearly every route has someone on it every hour.
      expect(here.size).toBeGreaterThanOrEqual(RIDDEN.length - 2);
      for (const r of lobby.riders) count.set(r.routeID, (count.get(r.routeID) ?? 0) + 1);
      const reversed = lobby.riders.filter((r) => r.reverse);
      expect(reversed.length / lobby.riders.length).toBeGreaterThan(0.15);
      expect(reversed.every((r) => reversible(RIDDEN.find((x) => x.id === r.routeID)!))).toBe(true);
    }
    for (const r of RIDDEN) expect(count.get(r.id) ?? 0, r.id).toBeGreaterThanOrEqual(24 * 2);
    // Flat routes are busier along their road than the classic climbs.
    const perKm = (id: string) => (count.get(id) ?? 0) / RIDDEN.find((r) => r.id === id)!.km;
    expect(perKm("polder-ring")).toBeGreaterThan(perKm("tour-of-aeolia"));
  });
});
