// The rider's power profile (spec/engine/rider-profile.md), ported from RiderProfile.swift: four dimension scores
// against Coggan's table, the rider type their pattern suggests, its strengths and limiter, and its confidence.
import { addSeconds, type Instant } from "../core/calendar";
import type { Activity, NudgeFocus, Sex } from "../core/models";
import { int, round, sortedBy } from "../core/swift";
import { TWENTY_MINUTE_FACTOR } from "./criticalPower";

export type PowerDimension = "neuromuscular" | "anaerobic" | "map" | "ftp";
export const POWER_DIMENSIONS: readonly PowerDimension[] = ["neuromuscular", "anaerobic", "map", "ftp"];

export const DIMENSION_INFO: Record<
  PowerDimension,
  { duration: number; title: string; durationLabel: string; effortToComplete: string; focus: NudgeFocus }
> = {
  neuromuscular: { duration: 5, title: "Sprint", durationLabel: "5 s", effortToComplete: "an all-out 5-second sprint", focus: "anaerobic" },
  anaerobic: { duration: 60, title: "Anaerobic", durationLabel: "1 min", effortToComplete: "an all-out 1-minute effort", focus: "anaerobic" },
  map: { duration: 300, title: "VO2max", durationLabel: "5 min", effortToComplete: "an all-out 5-minute effort", focus: "vo2max" },
  ftp: { duration: 1200, title: "Threshold", durationLabel: "FTP", effortToComplete: "an all-out 20-minute effort or an FTP test", focus: "threshold" },
};

export type RiderType = "sprinter" | "puncheur" | "climber" | "timeTrialist" | "allrounder";

export const RIDER_TYPE_INFO: Record<RiderType, { title: string; explanation: string; symbol: string }> = {
  sprinter: { title: "Sprinter", explanation: "Your sprint stands out: made for fast finishes and short, explosive efforts.", symbol: "bolt.fill" },
  puncheur: { title: "Puncheur", explanation: "Your 1 to 5 minute power stands out: made for short climbs, attacks and breaks.", symbol: "flame.fill" },
  climber: { title: "Climber", explanation: "Strong sustained power for your weight: made for long climbs.", symbol: "mountain.2.fill" },
  timeTrialist: { title: "Time trialist", explanation: "Strong sustained power in watts: made for time trials and long flat efforts.", symbol: "stopwatch.fill" },
  allrounder: { title: "All-rounder", explanation: "No duration stands out: at home on most terrain.", symbol: "circle.grid.cross.fill" },
};

/** How far the rider's curve carries the type: low 0, moderate 1, high 2, as Swift's raw values. */
export type ProfileConfidence = 0 | 1 | 2;
export const PROFILE_CONFIDENCE = { low: 0, moderate: 1, high: 2 } as const;
export const PROFILE_CONFIDENCE_TITLES: Record<ProfileConfidence, string> = {
  0: "Low confidence",
  1: "Moderate confidence",
  2: "High confidence",
};

export interface DimensionScore {
  dimension: PowerDimension;
  /** The best effort's watts; for threshold, FTP from the 20-minute best. */
  watts: number;
  wattsPerKg: number;
  /** Watts over the profile's FTP: 1 for threshold. */
  ratioToFTP: number;
  /** Where the W/kg sits from average untrained (0) to world champion (100), unclamped. */
  rawScore: number;
  date: Instant;
  /** Threshold from the rider's hand-set FTP rather than the 20-minute best. */
  isHandSet: boolean;
}

/** 0–100, as shown. */
export const dimensionScore = (s: DimensionScore): number => int(round(Math.min(100, Math.max(0, s.rawScore))));

export interface RiderProfile {
  scores: DimensionScore[];
  /** Dimensions with no recent maximal effort; the type needs all four. */
  missing: PowerDimension[];
  type?: RiderType;
  confidence?: ProfileConfidence;
  strengths: PowerDimension[];
  limiter?: PowerDimension;
  /** The table the scores were read against. */
  sex: Sex;
}

export type DimensionBests = Partial<Record<PowerDimension, { watts: number; date: Instant }>>;

export const RIDER_PROFILE = {
  windowDays: 90,
  staleDays: 42,
  allrounderSpread: 10.0,
  strengthMargin: 5.0,
  limiterSpread: 6.0,
  highLead: 10.0,
  moderateLead: 5.0,
  levelMassExponent: 0.32,
};
const RP = RIDER_PROFILE;

/** Coggan's table: average untrained (0) and world champion (100) W/kg for 5 s, 1 min, 5 min and FTP. */
const MENS: Record<PowerDimension, [number, number]> = {
  neuromuscular: [11.26, 25.18],
  anaerobic: [6.1, 11.5],
  map: [2.74, 7.6],
  ftp: [2.22, 6.6],
};
const WOMENS: Record<PowerDimension, [number, number]> = {
  neuromuscular: [9.29, 19.42],
  anaerobic: [5.03, 9.29],
  map: [2.26, 6.74],
  ftp: [1.83, 5.69],
};
/** A best under this multiple of FTP was almost certainly not all-out. */
const MAXIMAL_FLOOR: Partial<Record<PowerDimension, number>> = { neuromuscular: 2.5, anaerobic: 1.5, map: 1.1 };
const referenceMassKg = (sex: Sex) => (sex === "female" ? 60 : 73);

export const isProfileComplete = (p: RiderProfile): boolean => p.missing.length === 0;
export const profileScore = (p: RiderProfile, d: PowerDimension): DimensionScore | undefined => p.scores.find((s) => s.dimension === d);

/**
 * The profile from rides in the 90 days to `now`. `ftp` is the rider's FTP from settings or the estimate; a 20-minute
 * best well under it wasn't all-out. `handSetFTP` replaces the 20-minute best as threshold when it's newer.
 */
export function assessRiderProfile(
  activities: readonly Activity[],
  weightKg: number,
  ftp: number | undefined,
  now: Instant,
  sex?: Sex,
  handSetFTP?: { watts: number; date: Instant },
): RiderProfile {
  const since = addSeconds(now, -RP.windowDays * 86_400);
  const bests: DimensionBests = {};
  for (const a of activities) {
    if (!(a.startDate >= since && a.startDate <= now)) continue;
    for (const d of POWER_DIMENSIONS) {
      const watts = a.meanMax?.[String(DIMENSION_INFO[d].duration)];
      if (watts === undefined || !(watts > 0) || !(watts > (bests[d]?.watts ?? 0))) continue;
      bests[d] = { watts, date: a.startDate };
    }
  }
  return assessRiderProfileFromBests(bests, weightKg, ftp, now, sex, handSetFTP);
}

export function assessRiderProfileFromBests(
  input: DimensionBests,
  weightKg: number,
  ftp: number | undefined,
  now: Instant,
  sexIn?: Sex,
  handSetFTP?: { watts: number; date: Instant },
): RiderProfile {
  const mass = Math.max(weightKg, 30);
  const sex: Sex = sexIn ?? "male";
  const table = sex === "female" ? WOMENS : MENS;
  let missing: PowerDimension[] = [];
  const scores: DimensionScore[] = [];
  // Threshold first: every other dimension reads against it.
  const bests: DimensionBests = { ...input };
  if (bests.ftp) bests.ftp = { watts: bests.ftp.watts * TWENTY_MINUTE_FACTOR, date: bests.ftp.date };
  let handSet = false;
  if (handSetFTP && handSetFTP.watts > 0 && handSetFTP.date <= now && (bests.ftp ? handSetFTP.date > bests.ftp.date : true)) {
    bests.ftp = handSetFTP;
    handSet = true;
  }
  const profileFTP = bests.ftp?.watts;
  if (!handSet && profileFTP !== undefined && ftp !== undefined && profileFTP < ftp * 0.9) missing.push("ftp");
  for (const d of POWER_DIMENSIONS) {
    const best = bests[d];
    if (!best) {
      if (!missing.includes(d)) missing.push(d);
      continue;
    }
    const watts = best.watts;
    const ratio = profileFTP !== undefined ? watts / profileFTP : 0;
    const floor = MAXIMAL_FLOOR[d];
    if (floor !== undefined && profileFTP !== undefined && ratio < floor) missing.push(d);
    const [lo, hi] = table[d];
    const perKg = watts / mass;
    scores.push({
      dimension: d,
      watts,
      wattsPerKg: perKg,
      ratioToFTP: ratio,
      rawScore: ((perKg - lo) / (hi - lo)) * 100,
      date: best.date,
      isHandSet: d === "ftp" && handSet,
    });
  }
  missing = POWER_DIMENSIONS.filter((d) => missing.includes(d));
  if (missing.length > 0) return { scores, missing, strengths: [], sex };
  const raw = new Map(scores.map((s) => [s.dimension, s.rawScore] as const));
  let total = 0;
  for (const s of scores) total += s.rawScore;
  const mean = total / raw.size;
  const delta = (d: PowerDimension) => (raw.has(d) ? raw.get(d)! - mean : 0);
  const ordered = sortedBy(POWER_DIMENSIONS, (a, b) => delta(a) > delta(b));
  const values = [...raw.values()];
  const spread = Math.max(...values) - Math.min(...values);
  const strengths = spread < RP.allrounderSpread ? [] : ordered.filter((d) => delta(d) >= RP.strengthMargin);
  const limiter = spread < RP.limiterSpread ? undefined : ordered[ordered.length - 1];
  const sustained = sustainedRiderType(profileFTP ?? 0, mass, sex);
  const [type, lead] = classifyRider(delta, spread, sustained);
  let confidence: ProfileConfidence =
    type === "allrounder"
      ? spread < RP.limiterSpread ? 2 : 1
      : lead >= RP.highLead ? 2 : lead >= RP.moderateLead ? 1 : 0;
  const stale = addSeconds(now, -RP.staleDays * 86_400);
  if (scores.some((s) => s.date < stale) && confidence > 0) confidence = (confidence - 1) as ProfileConfidence;
  const out: RiderProfile = { scores, missing: [], type, confidence, strengths, sex };
  if (limiter !== undefined) out.limiter = limiter;
  return out;
}

/** Climber or time trialist: sustained power per kg (uphill) against per kg^0.32 (level ground), on one scale. */
export function sustainedRiderType(ftpWatts: number, weightKg: number, sex: Sex): RiderType {
  const uphill = ftpWatts / weightKg;
  const level = ftpWatts / Math.pow(weightKg, RP.levelMassExponent) / Math.pow(referenceMassKg(sex), 1 - RP.levelMassExponent);
  return uphill >= level ? "climber" : "timeTrialist";
}

/** The type from the strongest dimension against the rider's mean, and its lead over the nearest other type. */
export function classifyRider(delta: (d: PowerDimension) => number, spread: number, sustained: RiderType): [RiderType, number] {
  if (!(spread >= RP.allrounderSpread)) return ["allrounder", RP.allrounderSpread - spread];
  const nm = delta("neuromuscular"), ac = delta("anaerobic"), map = delta("map"), ftp = delta("ftp");
  const top = Math.max(nm, ac, map, ftp);
  if (top === nm) return ["sprinter", nm - Math.max(ac, map, ftp)];
  if (top === ac) return ["puncheur", ac - Math.max(nm, ftp)];
  if (top === map) return ac >= ftp ? ["puncheur", Math.min(map - nm, ac - ftp)] : [sustained, Math.min(map - nm, ftp - ac)];
  return [sustained, ftp - Math.max(nm, ac)];
}
