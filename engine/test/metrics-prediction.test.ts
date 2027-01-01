// FTP prediction, the fitted fatigue constant and RPE calibration rules (spec/engine/ftp-prediction.md,
// training-load.md, strength-load.md), ported from FTPPredictionTests.swift, FTPPredictionLogTests.swift,
// FatigueFitTests.swift and RPECalibrationTests.swift.
import { describe, expect, it } from "vitest";
import {
  type Activity,
  addSeconds,
  type FitnessPoint,
  fitFatigueDays,
  fitRPECalibration,
  FTP_PREDICTION,
  type FTPPrediction,
  type FTPPredictionRecord,
  type Instant,
  isPredictionHit,
  predictFTP,
  predictionTuning,
  riderResponse,
  scoreActivity,
  updatePredictionLog,
  bundledLibrary,
  estimatedTSS,
  strengthLogLoad,
  strengthMinutes,
  type StrengthLog,
} from "../src/index";
import { cal, ctxAt, epoch, profile, ride } from "./support/rules";

const ctx = ctxAt();
const today = cal.startOfDay(epoch(1_750_000_000));
const day = (offset: number) => cal.addDays(today, offset);

function fitness(start: number, end: number, days = 112): FitnessPoint[] {
  return Array.from({ length: days }, (_, index) => {
    const value = start + ((end - start) * index) / (days - 1);
    return { date: day(index - days + 1), tss: value, fitness: value, fatigue: value, form: 0 };
  });
}

function history(points: FitnessPoint[], wattsPerPoint: number, weeks = 16): [Instant, number][] {
  const out: [Instant, number][] = [];
  for (let offset = weeks - 1; offset >= 0; offset--) {
    const p = points.find((x) => cal.isSameDay(x.date, day(-7 * offset)));
    if (p) out.push([p.date, 200 + wattsPerPoint * p.fitness]);
  }
  return out;
}

function forecast(from: FitnessPoint, dailyTSS: number, days = 28): FitnessPoint[] {
  const points = [from];
  let f = from.fitness;
  for (let index = 1; index <= days; index++) {
    f += (dailyTSS - f) / 42;
    points.push({ date: day(index), tss: dailyTSS, fitness: f, fatigue: f, form: 0 });
  }
  return points;
}

describe("FTP prediction", () => {
  it("tooLittleHistoryMeansNoPrediction", () => {
    const f = fitness(40, 60);
    const h = history(f, 1);
    const ahead = forecast(f.at(-1)!, 70);
    expect(predictFTP(ctx, 260, h.slice(-5), f, ahead)).toBeUndefined();
    expect(predictFTP(ctx, 260, h, f.slice(-30), ahead)).toBeUndefined();
    expect(predictFTP(ctx, 260, h, f, ahead.slice(0, 10))).toBeUndefined();
    expect(predictFTP(ctx, 0, h, f, ahead)).toBeUndefined();
  });

  it("detrainingPlanGivesAFallingRange", () => {
    const f = fitness(40, 60);
    const p = predictFTP(ctx, 260, history(f, 1), f, forecast(f.at(-1)!, 0))!;
    expect(p.fitnessChange).toBeLessThan(-20);
    expect(p.high).toBeLessThan(260);
    expect(p.low).toBeLessThan(p.high);
    expect(cal.isSameDay(p.date, day(28))).toBe(true);
  });

  it("buildingPlanGivesARisingRangeWiderThanTheEstimateError", () => {
    const f = fitness(40, 50);
    const p = predictFTP(ctx, 260, history(f, 0.8), f, forecast(f.at(-1)!, 85))!;
    expect(p.fitnessChange).toBeGreaterThan(15);
    expect((p.low + p.high) / 2).toBeGreaterThan(260);
    expect(p.low).toBeGreaterThan(260 * 0.97);
    expect(p.high - p.low).toBeGreaterThan(260 * 0.06);
  });

  it("responseComesFromTheRidersTrendWithinBounds", () => {
    const f = fitness(40, 60);
    const h = history(f, 0.5);
    const { response, basis } = riderResponse(ctx, h, f);
    const mean = h.reduce((a, x) => a + x[1], 0) / 16;
    expect(basis).toBe("yourTrend");
    expect(Math.abs(response - 0.5 / mean)).toBeLessThan(1e-9);
    expect(riderResponse(ctx, history(f, -2), f).response).toBe(0.001);
    expect(riderResponse(ctx, history(f, 10), f).response).toBe(0.006);
  });

  it("flatFitnessFallsBackToATypicalResponse", () => {
    const f = fitness(55, 58);
    const { response, basis } = riderResponse(ctx, history(f, 1), f);
    expect(basis).toBe("typical");
    expect(response).toBe(FTP_PREDICTION.typicalResponse);
  });

  const prediction = (offset: number, change = 10): FTPPrediction => ({
    date: day(offset + 28),
    low: 255,
    high: 275,
    fitnessChange: change,
    basis: "typical",
  });

  it("aWeeklyPredictionIsLoggedAndChecked28DaysLater", () => {
    let log: FTPPredictionRecord[] = [];
    const step = (p: FTPPrediction | undefined, eFTP: number, offset: number) => {
      const r = updatePredictionLog(ctx, log, p, 260, eFTP, day(offset));
      log = r.records;
      return r.changed;
    };
    expect(step(prediction(0), 250, 0)).toBe(true);
    expect(step(prediction(3), 250, 3)).toBe(false);
    expect(step(prediction(7), 252, 7)).toBe(true);
    expect(log.length).toBe(2);
    expect(log.every((r) => r.actualChange === undefined)).toBe(true);
    expect(Math.abs(log[0]!.lowChange - (255 / 260 - 1))).toBeLessThan(1e-9);
    expect(log[0]!.eFTP).toBe(250);
    step(undefined, 260, 28);
    expect(Math.abs(log[0]!.actualChange! - 0.04)).toBeLessThan(1e-9);
    expect(isPredictionHit(log[0]!)).toBe(true);
    expect(log[1]!.actualChange).toBeUndefined();
    expect(JSON.parse(JSON.stringify(log))).toEqual(log);
  });

  it("aSeasonOfChecksTunesTheResponseAndSpread", () => {
    const records: FTPPredictionRecord[] = Array.from({ length: FTP_PREDICTION.seasonChecks }, (_, index) => {
      const change = (index % 10) - 3;
      const wobble = index < 10 ? 0.03 : -0.03;
      return { made: "2026-01-01", target: "2026-01-29", eFTP: 250, lowChange: -0.05, highChange: 0.05, fitnessChange: change, actualChange: 0.005 * change + wobble };
    });
    expect(predictionTuning(records.slice(0, -1))).toBeUndefined();
    const tuning = predictionTuning(records)!;
    expect(Math.abs(tuning.response - 0.005)).toBeLessThan(0.001);
    expect(Math.abs(tuning.estimateError - 0.03)).toBeLessThan(0.005);
    expect(tuning.checked).toBe(20);
    expect(tuning.hitRate).toBeGreaterThan(0);
    const f = fitness(50, 51);
    const h = history(f, 1);
    const ahead = forecast(f.at(-1)!, 80);
    const plain = predictFTP(ctx, 260, h, f, ahead)!;
    const tuned = predictFTP(ctx, 260, h, f, ahead, tuning)!;
    expect(plain.basis).toBe("typical");
    expect(tuned.basis).toBe("typical");
    expect(tuned.high - tuned.low).toBeGreaterThan(plain.high - plain.low);
  });
});

describe("fatigue fit", () => {
  const now = cal.startOfDay(epoch(1_780_000_000));
  function fatigueHistory(days: number, trueDays: number): Activity[] {
    const start = cal.addDays(now, -days);
    let f = 40;
    let fatigue = 40;
    const rides: Activity[] = [];
    for (let d = 0; d < days; d++) {
      const week = Math.trunc(d / 7);
      const tss = week % 4 === 3 ? 20 : week % 4 === 2 ? 110 : 70 + ((d * 37) % 30);
      const form = f - fatigue;
      f += (tss - f) / 42;
      fatigue += (tss - fatigue) / trueDays;
      const noise = 0.02 * Math.sin(d * 12.9898) * Math.cos(d * 4.1414);
      const twenty = 260 * (1 + 0.006 * form + noise);
      rides.push(ride(`d${d}`, addSeconds(cal.addDays(start, d), 9 * 3600), { tss, meanMax: { "300": twenty * 1.15, "1200": twenty } }));
    }
    return rides;
  }
  const fitCtx = ctxAt(now);

  it("aYearOfDataFitsTheRidersFatigueConstant", () => {
    const fitted = fitFatigueDays(fitCtx, fatigueHistory(400, 11))!;
    expect(fitted).toBeGreaterThanOrEqual(10);
    expect(fitted).toBeLessThanOrEqual(12);
  });

  it("underAYearItStaysOff", () => {
    expect(fitFatigueDays(fitCtx, fatigueHistory(300, 11))).toBeUndefined();
  });

  it("aRiderWhoFitsTheDefaultKeepsIt", () => {
    expect(fitFatigueDays(fitCtx, fatigueHistory(400, 7))).toBeUndefined();
  });
});

describe("RPE calibration", () => {
  const rides = (count: number): Activity[] =>
    Array.from({ length: count }, (_, i) => {
      const rpe = 3 + (i % 7);
      const hours = 1 + (i % 3) * 0.5;
      return ride(`r${i}`, epoch(i * 86_400), {
        durationSec: Math.trunc(hours * 3600),
        avgPower: 200,
        tss: hours * 100 * 0.8 * Math.pow(rpe / 10, 1.5),
        sessionRPE: rpe,
      });
    });

  it("twentyRatedRidesWithPowerCalibrateTheMapping", () => {
    expect(fitRPECalibration(rides(19))).toBeUndefined();
    const unrated = rides(30).map((r, i) => (i % 2 === 0 ? { ...r, sessionRPE: undefined } : r));
    expect(fitRPECalibration(unrated)).toBeUndefined();
    const fit = fitRPECalibration(rides(20))!;
    expect(fit.rides).toBe(20);
    expect(Math.abs(fit.scale - 0.8)).toBeLessThan(0.01);
    expect(Math.abs(fit.exponent - 1.5)).toBeLessThan(0.01);
    const log = {
      id: "s",
      templateID: "none",
      performedAt: epoch(1_780_000_000),
      durationMinutes: 60,
      exercises: [{ exerciseID: "squat", sets: [{ id: "x", reps: 5, weightKg: 80, completed: true }] }],
      notes: "",
      sessionRPE: 7,
      updatedAt: epoch(1_780_000_000),
    };
    const activity: Activity = { ...ride("s", epoch(1_780_000_000)), sport: "strength", name: "Strength", strength: log };
    const calibrated = scoreActivity(ctx, activity, 250, profile({ rpeCalibration: fit })).activity.tss!;
    const conventional = scoreActivity(ctx, activity, 250, profile()).activity.tss!;
    expect(Math.abs(calibrated - 80 * Math.pow(0.7, 1.5))).toBeLessThan(1);
    expect(Math.abs(conventional - 49)).toBeLessThan(1);
  });

  it("theFitStaysInBoundsAndNeedsASpreadForItsExponent", () => {
    const flat = rides(20).map((r) => ({ ...r, sessionRPE: 6, tss: (r.durationSec / 3600) * 300 }));
    const fit = fitRPECalibration(flat)!;
    expect(fit.exponent).toBe(2);
    expect(fit.scale).toBe(1.5);
  });
});

describe("strength load", () => {
  const lib = bundledLibrary();
  const template = lib.strengthSession("str-foundation-a")!;
  const logOf = (minutes: number, weightKg: number, rpe: number): StrengthLog => ({
    id: "l",
    templateID: template.id,
    performedAt: epoch(1_780_000_000),
    durationMinutes: minutes,
    exercises: template.exercises.map((e) => ({
      exerciseID: e.exerciseID,
      sets: Array.from({ length: e.sets }, (_, k) => ({ id: `${e.exerciseID}-${k}`, reps: 6, weightKg, rpe, completed: true })),
    })),
    notes: "",
    updatedAt: epoch(1_780_000_000),
  });

  it("strengthSessionsCoverEveryEquipmentAndHaveLoad", () => {
    for (const session of lib.strengthSessions) {
      expect(strengthMinutes(session), session.id).toBeGreaterThanOrEqual(20);
      expect(strengthMinutes(session), session.id).toBeLessThanOrEqual(75);
      expect(estimatedTSS(session), session.id).toBeGreaterThan(5);
      expect(estimatedTSS(session), session.id).toBeLessThan(80);
      for (const item of session.exercises) {
        const exercise = lib.exercise(item.exerciseID);
        expect(exercise, item.exerciseID).toBeDefined();
        for (const equipment of ["gym", "home", "none"] as const) expect(exercise?.variants[equipment]).toBeDefined();
      }
    }
    const patterns = new Set(lib.catalog.exercises.map((e) => e.pattern));
    for (const pattern of ["squat", "hinge", "lunge", "stepUp", "antiExtension", "plyometric"] as const) expect(patterns.has(pattern)).toBe(true);
  });

  it("strengthLogLoadCountsCompletedSetsAndRPE", () => {
    const full = logOf(50, 60, 8);
    const half = { ...full, exercises: full.exercises.map((e) => ({ ...e, sets: e.sets.slice(0, 1) })) };
    const fullLoad = strengthLogLoad(full, template);
    expect(fullLoad).toBeGreaterThan(35);
    expect(fullLoad).toBeLessThan(70);
    expect(strengthLogLoad(half, template)).toBeLessThan(fullLoad);
  });

  it("sessionRPEWinsAndHeavyWeightsAddNothing", () => {
    const log = logOf(60, 40, 6);
    const heavy = logOf(60, 140, 6);
    expect(strengthLogLoad(heavy, template)).toBe(strengthLogLoad(log, template));
    expect(Math.abs(strengthLogLoad({ ...log, sessionRPE: 8 }, template) - 64)).toBeLessThan(0.01);
  });
});
