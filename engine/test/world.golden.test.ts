// The lobby's golden: the roster and who rides at a few moments, frozen from here. The ride engine replays it
// (ride-engine sim tests/lobby_golden.rs) so its offline lobby is the backend's to the rider. `WRITE_LOBBY_GOLDEN=1`
// rewrites it, deliberately, when the lobby's rules change.
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import { FOLLOWERS, OTHERS, PACERS, lobbyAt, people } from "../src/index";

const FILE = fileURLToPath(new URL("./golden/world/lobby.json", import.meta.url));
/** 2026-12-30 UTC at night, early morning, late morning, the evening rush and the last second of the day. */
const MOMENTS = [1798600620, 1798616730, 1798631200, 1798655600, 1798675199];

const golden = () => ({ people: people(), lobbies: MOMENTS.map(lobbyAt) });

describe("the lobby", () => {
  it("is the frozen golden, so the ride engine's offline lobby is the same", () => {
    const now = golden();
    if (process.env.WRITE_LOBBY_GOLDEN || !existsSync(FILE)) writeFileSync(FILE, `${JSON.stringify(now, null, 1)}\n`);
    expect(now).toEqual(JSON.parse(readFileSync(FILE, "utf8")));
  });

  it("is the same for everyone asking at the same moment and drifts slowly", () => {
    const a = lobbyAt(MOMENTS[3]!), b = lobbyAt(MOMENTS[3]!);
    expect(a).toEqual(b);
    const later = lobbyAt(MOMENTS[3]! + 60);
    const gone = a.riders.filter((r) => !later.riders.some((l) => l.id === r.id)).length;
    expect(gone).toBeLessThanOrEqual(4);
  });

  it("has pacers' groups of 8 to 15 and others round 60 to 80 by the hour", () => {
    for (const at of MOMENTS) {
      const lobby = lobbyAt(at);
      for (const pacer of PACERS) {
        const n = lobby.riders.filter((r) => r.leader === pacer.id).length;
        expect(n).toBeGreaterThanOrEqual(FOLLOWERS[0]);
        expect(n).toBeLessThanOrEqual(FOLLOWERS[1]);
      }
      const others = lobby.riders.filter((r) => r.leader === null || r.leader >= 1000).length;
      expect(others).toBeGreaterThan(OTHERS[0] - 20);
      expect(others).toBeLessThan(OTHERS[1] + 20);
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
});
