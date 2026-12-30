// Parity with ZephyrKit's FIT decoder on rides FITEncoder wrote (Golden/FITActivityGoldenTests.swift), and the rides
// read back from those bytes against the activities the app recorded.
import { describe, expect, it } from "vitest";
import { type Activity, decodeFIT, defaultProfile, type FITMessage, readFITRide, scoreActivity } from "../src/index";
import { fixtureBytes } from "./support/fixtures";
import { expectParity, goldenContext, loadGolden } from "./support/golden";

function asJSON(messages: FITMessage[]) {
  return messages.map((m) => ({
    global: m.global,
    fields: Object.fromEntries(
      [...m.fields].map(([n, v]) => [String(n), "bytes" in v ? { bytes: Buffer.from(v.bytes).toString("base64") } : v]),
    ),
  }));
}

const file = loadGolden("fit/activities");
const bytesOf = (input: { base64?: string; fixture?: string }) =>
  input.fixture ? fixtureBytes(input.fixture) : new Uint8Array(Buffer.from(input.base64!, "base64"));

/** FIT stores distance in centimetres and altitude in fifths of a metre; everything else the recorder keeps whole. */
const TOLERANCE = { distance: 0.005 + 1e-9, altitude: 0.1 + 1e-9, figure: 1e-9 };

function expectClose(actual: number[] | undefined, expected: number[] | undefined, tolerance: number, label: string) {
  expect(actual?.length, label).toBe(expected?.length);
  for (let k = 0; k < (expected?.length ?? 0); k++) {
    expect(Math.abs(actual![k]! - expected![k]!), `${label}[${k}]`).toBeLessThanOrEqual(tolerance);
  }
}

describe("FIT activities parity", () => {
  it("decodes every message as FITDecoder does", () => {
    for (const c of file.cases) expectParity({ messages: asJSON(decodeFIT(bytesOf(c.input))) }, c);
  });

  it("reads each recorded ride back as the app recorded it", () => {
    const ctx = goldenContext(file);
    for (const c of file.cases.filter((c) => c.input.activity)) {
      const recorded = c.input.activity as Activity;
      const ride = readFITRide(bytesOf(c.input))!;
      const s = recorded.streams!;
      expect(ride.startDate, c.name).toBe(recorded.startDate);
      expect(ride.sport, c.name).toBe(recorded.sport);
      expect(ride.streams.time, c.name).toEqual(s.time);
      expect(ride.streams.power, c.name).toEqual(s.power);
      expect(ride.streams.heartRate, c.name).toEqual(s.heartRate);
      expect(ride.streams.cadence, c.name).toEqual(s.cadence);
      expectClose(ride.streams.distance, s.distance, TOLERANCE.distance, `${c.name} distance`);
      expectClose(ride.streams.altitude, s.altitude, TOLERANCE.altitude, `${c.name} altitude`);
      expect(ride.streams.latlng, c.name).toBeUndefined();
      expect(ride.durationSec, c.name).toBe(recorded.durationSec);
      expect(ride.movingSec, c.name).toBe(recorded.movingSec);
      for (const key of ["avgHeartRate", "maxHeartRate", "avgCadence", "kilojoules"] as const) {
        expectClose([ride[key] ?? NaN].filter(Number.isFinite), [recorded[key] ?? NaN].filter(Number.isFinite), TOLERANCE.figure, `${c.name} ${key}`);
      }
      expect(ride.laps.map(({ startSec, durationSec }) => [startSec, durationSec]), c.name).toEqual(
        recorded.laps.map(({ startSec, durationSec }) => [startSec, durationSec]),
      );
      expectClose(ride.laps.map((l) => l.avgPower!), recorded.laps.map((l) => l.avgPower!), TOLERANCE.figure, `${c.name} laps`);
      expectClose(ride.laps.map((l) => l.avgHeartRate!), recorded.laps.map((l) => l.avgHeartRate!), TOLERANCE.figure, `${c.name} lap hr`);

      // Scored from the FIT alone, the ride's load is the one the app scored live.
      const scored = scoreActivity(ctx, { ...ride, id: "x", source: "zephyr", name: "x" }, 250, defaultProfile(ctx, { maxHeartRate: 190 })).activity;
      for (const key of ["normalizedPower", "avgPower", "tss"] as const) {
        expect(Math.abs(scored[key]! - recorded[key]!), `${c.name} ${key}`).toBeLessThanOrEqual(1e-9 * Math.max(1, recorded[key]!));
      }
      expect(scored.meanMax, c.name).toEqual(recorded.meanMax);
    }
  });

  it("finds no ride in a workout file", () => {
    expect(readFITRide(fixtureBytes("intervals.fit"))).toBeUndefined();
  });
});
