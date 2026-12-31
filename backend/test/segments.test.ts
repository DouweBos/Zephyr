import { SegmentsAnswer } from "@zephyr/api";
import { type Activity, aeolia, islandBoard } from "@zephyr/engine";
import { describe, expect, it } from "vitest";
import { riderName, segmentBestWrites, withoutTraces } from "../src/segments";
import { makeService } from "./helpers";

const trace = (seconds: number) => Array.from({ length: 101 }, (_, k) => (seconds * k) / 100);
const ride = (id: string, efforts: { segmentID: string; seconds: number; erg?: boolean }[]) =>
  ({
    id,
    startDate: `2027-01-0${id.slice(-1)}T08:00:00Z`,
    segmentEfforts: efforts.map((e) => ({ ...e, trace: trace(e.seconds) })),
  }) as unknown as Activity;

describe("segment bests", () => {
  it("keeps the fastest effort and its trace", async () => {
    const svc = makeService();
    const write = async (a: Activity) => svc.env.DB.batch(segmentBestWrites(svc.env, "user_1", "Sam", [a], 1));
    await write(ride("ride-1", [{ segmentID: "beacon-hill", seconds: 400 }, { segmentID: "beacon-hill", seconds: 390 }]));
    await write(ride("ride-2", [{ segmentID: "beacon-hill", seconds: 420 }, { segmentID: "havenmouth-sprint", seconds: 31, erg: true }]));
    const res = await svc.call("GET", "/api/world/segments", { token: svc.token() });
    const { segments } = SegmentsAnswer.parse(res.json);
    const hill = segments.find((s) => s.segmentID === "beacon-hill")!.best!;
    expect(hill.seconds).toBe(390);
    expect(hill.riddenAt).toBe("2027-01-01T08:00:00Z");
    expect(hill.trace[50]).toBe(195);
    expect(segments.find((s) => s.segmentID === "havenmouth-sprint")!.best).toMatchObject({ seconds: 31, erg: true });
    // A faster ride later takes over.
    await write(ride("ride-3", [{ segmentID: "beacon-hill", seconds: 380 }]));
    const again = SegmentsAnswer.parse((await svc.call("GET", "/api/world/segments", { token: svc.token() })).json);
    expect(again.segments.find((s) => s.segmentID === "beacon-hill")!.best!.seconds).toBe(380);
  });

  it("answers your bests", async () => {
    const svc = makeService();
    await svc.env.DB.batch(segmentBestWrites(svc.env, "user_2", "Alex", [ride("ride-1", [{ segmentID: "beacon-hill", seconds: 350 }])], 1));
    const { segments } = SegmentsAnswer.parse((await svc.call("GET", "/api/world/segments", { token: svc.token() })).json);
    expect(segments.map((s) => s.segmentID)).toEqual(aeolia.segmentIDs);
    expect(segments.every((s) => s.best === null), "Alex's best isn't yours").toBe(true);
    const onRoute = SegmentsAnswer.parse((await svc.call("GET", "/api/world/segments?route=alpe-dhuez", { token: svc.token() })).json);
    expect(onRoute.segments.map((s) => s.segmentID)).toEqual(["alpe-dhuez"]);
    expect((await svc.call("GET", "/api/world/segments?route=nowhere", { token: svc.token() })).status).toBe(404);
    expect((await svc.call("GET", "/api/world/segments")).status).toBe(401);
  });

  it("ranks the island and real riders the same for everyone", async () => {
    const svc = makeService();
    await svc.env.DB.batch([
      ...segmentBestWrites(svc.env, "user_1", "Sam", [ride("ride-1", [{ segmentID: "beacon-hill", seconds: 600 }])], 1),
      ...segmentBestWrites(svc.env, "user_2", "Alex", [ride("ride-2", [{ segmentID: "beacon-hill", seconds: 500 }])], 1),
    ]);
    const ask = async (sub: string) =>
      SegmentsAnswer.parse((await svc.call("GET", "/api/world/segments?route=beacon-loop", { token: svc.token(sub) })).json)
        .segments.find((s) => s.segmentID === "beacon-hill")!;
    const sam = await ask("user_1");
    const seconds = sam.board.map((e) => e.seconds);
    expect(seconds).toEqual([...seconds].sort((a, b) => a - b));
    expect(sam.board.length).toBeGreaterThan(50);
    expect(sam.board.filter((e) => e.you)).toEqual([{ name: "Sam", seconds: 600, you: true }]);
    expect(sam.board).toContainEqual({ name: "Alex", seconds: 500 });
    expect(sam.best?.seconds).toBe(600);
    // Alex sees the same island riders in the same times.
    const alex = await ask("user_2");
    expect(alex.board.map((e) => [e.name, e.seconds])).toEqual(sam.board.map((e) => [e.name, e.seconds]));
    expect(alex.board.find((e) => e.you)?.name).toBe("Alex");
    expect(islandBoard("beacon-hill")).toEqual(islandBoard("beacon-hill"));
  });

  it("stores rides without their traces and names riders by their first name", () => {
    const stored = withoutTraces(ride("ride-1", [{ segmentID: "beacon-hill", seconds: 350 }]));
    expect((stored.segmentEfforts as Record<string, unknown>[])[0]).not.toHaveProperty("trace");
    expect(riderName("Sam de Vries")).toBe("Sam");
    expect(riderName(undefined)).toBe("Rider");
  });
});
