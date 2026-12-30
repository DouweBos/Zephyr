// Where FTP might be in four weeks if the plan is ridden, and the log that checks and tunes it
// (spec/engine/ftp-prediction.md), ported from FTPPrediction.swift and FTPPredictionLog.swift.
import type { EngineContext } from "../core/context";
import type { FTPPredictionRecord, Instant } from "../core/models";
import { maxOf, minOf, round } from "../core/swift";
import type { FitnessPoint } from "./fitness";

export type FTPPredictionBasis = "yourTrend" | "typical";

/** A range shown beside the estimate, never used for zones or planning. */
export interface FTPPrediction {
  date: Instant;
  low: number;
  high: number;
  fitnessChange: number;
  basis: FTPPredictionBasis;
}

/** What a season of checked predictions says about this rider. */
export interface FTPPredictionTuning {
  response: number;
  estimateError: number;
  checked: number;
  /** Share of checked predictions whose range held the eFTP 28 days later. */
  hitRate: number;
}

export const FTP_PREDICTION = {
  horizonDays: 28,
  minimumHorizonDays: 14,
  minimumEstimates: 6,
  minimumHistoryDays: 42,
  minimumFitnessSpread: 8.0,
  typicalResponse: 0.003,
  responseRange: [0.001, 0.006] as const,
  responseSpread: { low: 0.5, high: 1.5 },
  estimateError: 0.03,
  everyDays: 7,
  seasonChecks: 20,
  errorRange: [0.02, 0.08] as const,
  keptRecords: 104,
};

const P = FTP_PREDICTION;
const clamp = (x: number, [lo, hi]: readonly [number, number]) => Math.min(Math.max(x, lo), hi);

/** Undefined without six weekly estimates, six weeks of fitness and two weeks of plan ahead. */
export function predictFTP(
  ctx: EngineContext,
  currentFTP: number,
  history: readonly [Instant, number][],
  fitness: readonly FitnessPoint[],
  forecast: readonly FitnessPoint[],
  tuning?: FTPPredictionTuning,
): FTPPrediction | undefined {
  const today = fitness[fitness.length - 1];
  if (!(currentFTP > 0) || history.length < P.minimumEstimates || fitness.length < P.minimumHistoryDays || !today) return undefined;
  if (!(forecast.length > P.minimumHorizonDays)) return undefined;
  const target = forecast[Math.min(P.horizonDays, forecast.length - 1)]!;
  const change = target.fitness - today.fitness;
  const { response, basis } = riderResponse(ctx, history, fitness, tuning?.response ?? P.typicalResponse);
  const estimateError = tuning?.estimateError ?? P.estimateError;
  const ends = [response * P.responseSpread.low * change, response * P.responseSpread.high * change];
  const low = currentFTP * (1 + (minOf(ends) ?? 0) - estimateError);
  const high = currentFTP * (1 + (maxOf(ends) ?? 0) + estimateError);
  return { date: target.date, low: round(low), high: round(high), fitnessChange: change, basis };
}

/** The least-squares slope of weekly eFTP on that day's fitness, as a share of mean eFTP per fitness point. */
export function riderResponse(
  ctx: EngineContext,
  history: readonly [Instant, number][],
  fitness: readonly FitnessPoint[],
  typical: number = P.typicalResponse,
): { response: number; basis: FTPPredictionBasis } {
  const byDay = new Map<Instant, number>();
  for (const p of fitness) byDay.set(ctx.cal.startOfDay(p.date), p.fitness);
  const pairs: [number, number][] = [];
  for (const [date, watts] of history) {
    const f = byDay.get(ctx.cal.startOfDay(date));
    if (f !== undefined) pairs.push([f, watts]);
  }
  const lo = minOf(pairs.map((p) => p[0]));
  const hi = maxOf(pairs.map((p) => p[0]));
  if (pairs.length < P.minimumEstimates || lo === undefined || hi === undefined || !(hi - lo >= P.minimumFitnessSpread)) {
    return { response: typical, basis: "typical" };
  }
  const count = pairs.length;
  let sx = 0;
  let sy = 0;
  for (const [x, y] of pairs) {
    sx += x;
    sy += y;
  }
  const meanX = sx / count;
  const meanY = sy / count;
  let covariance = 0;
  let variance = 0;
  for (const [x, y] of pairs) covariance += (x - meanX) * (y - meanY);
  for (const [x] of pairs) variance += (x - meanX) * (x - meanX);
  const slope = covariance / variance / meanY;
  return { response: clamp(slope, P.responseRange), basis: "yourTrend" };
}

export function isPredictionHit(record: FTPPredictionRecord): boolean | undefined {
  return record.actualChange === undefined ? undefined : record.actualChange >= record.lowChange && record.actualChange <= record.highChange;
}

/**
 * Adds today's prediction when the last one is a week old, and checks any whose day has come. Returns the new records
 * and whether they changed.
 */
export function updatePredictionLog(
  ctx: EngineContext,
  input: readonly FTPPredictionRecord[],
  prediction: FTPPrediction | undefined,
  currentFTP: number,
  eFTP: number,
  today: Instant,
): { records: FTPPredictionRecord[]; changed: boolean } {
  const day = ctx.cal.day(today);
  let changed = false;
  let records = input.map((r) => {
    if (r.actualChange === undefined && r.target <= day && eFTP > 0) {
      changed = true;
      return { ...r, actualChange: eFTP / r.eFTP - 1 };
    }
    return r;
  });
  const weekAgo = ctx.cal.day(ctx.cal.addDays(today, -P.everyDays));
  const last = records[records.length - 1];
  const due = last === undefined ? true : last.made <= weekAgo;
  if (due && prediction && currentFTP > 0 && eFTP > 0) {
    records.push({
      made: day,
      target: ctx.cal.day(prediction.date),
      eFTP,
      lowChange: prediction.low / currentFTP - 1,
      highChange: prediction.high / currentFTP - 1,
      fitnessChange: prediction.fitnessChange,
    });
    changed = true;
  }
  if (records.length > P.keptRecords) records = records.slice(records.length - P.keptRecords);
  return { records, changed };
}

/** Undefined until a season of predictions is checked: the least-squares response and the spread of what's left. */
export function predictionTuning(records: readonly FTPPredictionRecord[]): FTPPredictionTuning | undefined {
  const checked = records.flatMap((r) =>
    r.actualChange === undefined ? [] : [[r.fitnessChange, r.actualChange, isPredictionHit(r) === true] as const],
  );
  if (checked.length < P.seasonChecks) return undefined;
  let sxx = 0;
  let sxy = 0;
  for (const c of checked) sxx += c[0] * c[0];
  for (const c of checked) sxy += c[0] * c[1];
  const slope = sxx > 0 ? sxy / sxx : P.typicalResponse;
  const response = clamp(slope, P.responseRange);
  let sq = 0;
  for (const c of checked) sq += Math.pow(c[1] - response * c[0], 2);
  const residual = Math.sqrt(sq / checked.length);
  const error = clamp(residual, P.errorRange);
  const hits = checked.filter((c) => c[2]).length / checked.length;
  return { response, estimateError: error, checked: checked.length, hitRate: hits };
}
