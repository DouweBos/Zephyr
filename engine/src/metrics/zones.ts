// Coggan's power zones and Friel's heart-rate zones (spec/engine/power-zones.md), ported from Zones.swift.
import { round } from "../core/swift";

/** A training zone as a fraction of FTP (power) or threshold heart rate; `upper` is nil for the open top zone. */
export interface Zone {
  index: number;
  name: string;
  lower: number;
  upper?: number;
}

export const POWER_ZONES: readonly Zone[] = [
  { index: 1, name: "Recovery", lower: 0, upper: 0.56 },
  { index: 2, name: "Endurance", lower: 0.56, upper: 0.76 },
  { index: 3, name: "Tempo", lower: 0.76, upper: 0.91 },
  { index: 4, name: "Threshold", lower: 0.91, upper: 1.06 },
  { index: 5, name: "VO2max", lower: 1.06, upper: 1.21 },
  { index: 6, name: "Anaerobic", lower: 1.21, upper: 1.5 },
  { index: 7, name: "Neuromuscular", lower: 1.5 },
];

export const HEART_RATE_ZONES: readonly Zone[] = [
  { index: 1, name: "Recovery", lower: 0, upper: 0.81 },
  { index: 2, name: "Aerobic", lower: 0.81, upper: 0.9 },
  { index: 3, name: "Tempo", lower: 0.9, upper: 0.94 },
  { index: 4, name: "Threshold", lower: 0.94, upper: 1.0 },
  { index: 5, name: "VO2max", lower: 1.0 },
];

export function zoneContains(zone: Zone, fraction: number): boolean {
  return fraction >= zone.lower && (zone.upper === undefined || fraction < zone.upper);
}

export function powerZone(fraction: number): Zone {
  let found: Zone | undefined;
  for (const z of POWER_ZONES) if (fraction >= z.lower) found = z;
  return found ?? POWER_ZONES[0]!;
}

/** The zone's watt range for a given FTP, rounded to whole watts. */
export function zoneWatts(zone: Zone, ftp: number): [number, number] {
  const low = round(zone.lower * ftp);
  const high = round((zone.upper ?? 2.0) * ftp);
  return [low, Math.max(low, high - 1)];
}
