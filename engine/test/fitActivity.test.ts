import { describe, expect, it } from "vitest";
import { elevationGain, FITDecodeFailure, readFITRide } from "../src/index";
import { type FITField, fitTime, semicircles, writeFIT } from "./support/fitWriter";

const START = "2026-06-01T07:00:00Z";
const t = (s: number) => fitTime(START, s);

/** An outdoor head unit's file: a record every 2 s with position, speed and barometric altitude, no distance field. */
function outdoorRide(opts: { pauseAt?: number; sport?: number } = {}) {
  const messages: { global: number; fields: FITField[] }[] = [
    { global: 0, fields: [[0, "enum", 4], [4, "u32", t(0)]] },
    { global: 21, fields: [[253, "u32", t(0)], [0, "enum", 0], [1, "enum", 0]] },
  ];
  for (let s = 0; s <= 40; s += 2) {
    if (opts.pauseAt !== undefined && s === opts.pauseAt) {
      messages.push({ global: 21, fields: [[253, "u32", t(s - 1)], [0, "enum", 0], [1, "enum", 4]] });
      messages.push({ global: 21, fields: [[253, "u32", t(s)], [0, "enum", 0], [1, "enum", 0]] });
    }
    messages.push({
      global: 20,
      fields: [
        [253, "u32", t(s)],
        [0, "s32", semicircles(52 + s * 1e-4)],
        [1, "s32", semicircles(4.9)],
        [73, "u32", 8000],
        [78, "u32", (10 + s / 2 + 500) * 5],
        [7, "u16", 200 + s],
        [3, "u8", s === 0 ? undefined : 140],
        [4, "u8", 90],
      ],
    });
  }
  messages.push({
    global: 19,
    fields: [[253, "u32", t(20)], [2, "u32", t(0)], [7, "u32", 20_000], [19, "u16", 999]],
  });
  messages.push({
    global: 19,
    fields: [[253, "u32", t(41)], [2, "u32", t(20)], [7, "u32", 21_000], [19, "u16", 999]],
  });
  messages.push({
    global: 18,
    fields: [[253, "u32", t(41)], [2, "u32", t(0)], [7, "u32", 41_000], [5, "enum", opts.sport ?? 2], [6, "enum", 0], [20, "u16", 999], [34, "u16", 999]],
  });
  return writeFIT(messages);
}

describe("readFITRide", () => {
  it("fills smart recording to one sample a second and keeps the head unit's position", () => {
    const ride = readFITRide(outdoorRide())!;
    expect(ride.startDate).toBe(START);
    expect(ride.sport).toBe("ride");
    expect(ride.streams.time).toEqual(Array.from({ length: 41 }, (_, k) => k));
    expect(ride.durationSec).toBe(41);
    expect(ride.movingSec).toBeUndefined();
    // Sensors hold between records; distance comes from speed, position and altitude ease across.
    expect(ride.streams.power!.slice(0, 4)).toEqual([200, 200, 202, 202]);
    expect(ride.streams.distance![40]).toBeCloseTo(320, 6);
    expect(ride.streams.latlng![1]![0]).toBeCloseTo(52.0001, 6);
    expect(ride.streams.latlng![1]![1]).toBeCloseTo(4.9, 6);
    expect(ride.streams.altitude![1]).toBeCloseTo(10.5, 6);
    expect(ride.distanceM).toBeCloseTo(320, 6);
    expect(ride.elevationM).toBeCloseTo(20, 6);
    // The first record's missing heart rate stays out of the average, as the app records it.
    expect(ride.avgHeartRate).toBe(140);
    expect(ride.streams.heartRate![0]).toBe(0);
    expect(ride.avgCadence).toBe(90);
    // The device's own lap and session figures (999 W) are ignored; laps average the samples.
    expect(ride.laps.map((l) => [l.startSec, l.durationSec])).toEqual([[0, 20], [20, 21]]);
    expect(ride.laps[0]!.avgPower).toBeCloseTo(209, 6);
    expect(ride.kilojoules).toBeCloseTo(ride.streams.power!.reduce((a, b) => a + b, 0) / 1000, 9);
  });

  it("leaves a stopped timer's gap unfilled", () => {
    const ride = readFITRide(outdoorRide({ pauseAt: 20 }))!;
    // The pause sits between 18 s and 20 s: no sample at 19 s.
    expect(ride.streams.time).not.toContain(19);
    expect(ride.streams.time.length).toBe(40);
    expect(ride.durationSec).toBe(41);
    expect(ride.movingSec).toBe(40);
  });

  it("tells other sports apart and refuses bytes that aren't FIT", () => {
    expect(readFITRide(outdoorRide({ sport: 1 }))!.sport).toBe("other");
    expect(() => readFITRide(new TextEncoder().encode("not a fit file at all"))).toThrow(FITDecodeFailure);
    const damaged = outdoorRide();
    damaged[60] ^= 0xff;
    expect(() => readFITRide(damaged)).toThrow(FITDecodeFailure);
  });

  it("counts climbing past a metre of noise", () => {
    expect(elevationGain([10, 10.4, 10, 10.4, 10, 12, 11.5, 13])).toBeCloseTo(3, 9);
  });
});
