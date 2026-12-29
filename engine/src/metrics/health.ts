// Health markers against the rider's own rolling baseline (spec/engine/readiness.md), ported from HealthBaseline.swift,
// HealthReadings.swift and SyncedHealth.swift. Readings are what HealthKit gives the iPhone; markers are the daily
// summaries that sync.
import type { EngineContext } from "../core/context";
import type { AthleteProfile, DayString, HealthMarker, HealthMarkerKind, Instant } from "../core/models";
import { int, maxBy, round, sortedBy } from "../core/swift";

/** One dated reading: HRV in milliseconds (SDNN) or resting heart rate in bpm, with the app or device that wrote it. */
export interface HealthSample {
  date: Instant;
  value: number;
  source?: string;
}

/** A night's sleep, dated by the morning it ended; durations in seconds. */
export interface SleepNight {
  date: Instant;
  asleep: number;
  deep?: number;
  rem?: number;
}

export interface HealthReadings {
  hrv: HealthSample[];
  restingHeartRate: HealthSample[];
  sleep: SleepNight[];
}

export const HEALTH_MARKER_KINDS: readonly HealthMarkerKind[] = ["hrv", "restingHeartRate", "sleep"];

/** What one marker can say today. */
export type HealthReading =
  | { state: "noData" }
  | { state: "learning"; days: number }
  | { state: "notRecent" }
  | { state: "ready"; marker: HealthMarker };

export const HEALTH_RECENT_DAYS = 7;
export const HEALTH_MINIMUM_RECENT_DAYS = 3;
export const HEALTH_BASELINE_DAYS = 28;
export const HEALTH_MINIMUM_BASELINE_DAYS = 14;
const HRV_BAND = 0.5;
const RESTING_BAND = 1.0;
const SLEEP_BAND = 1.0;
const HRV_FLOOR = 0.03;
const RESTING_FLOOR = 2.0;
const SLEEP_FLOOR = 0.25;
/** Six hours or less costs performance whatever the rider's normal. */
const SHORT_SLEEP_HOURS = 6.0;
/** Under seven hours is short sleep for athletes. */
export const ENOUGH_SLEEP_HOURS = 7.0;

export const HEALTH_MARKER_TITLES: Record<HealthMarkerKind, string> = { hrv: "HRV", restingHeartRate: "Resting HR", sleep: "Sleep" };

function hours(value: number): string {
  const minutes = int(round(value * 60));
  return `${Math.trunc(minutes / 60)}h ${String(minutes % 60).padStart(2, "0")}m`;
}

export function formatMarkerValue(kind: HealthMarkerKind, value: number): string {
  if (kind === "hrv") return `${int(round(value))} ms`;
  if (kind === "restingHeartRate") return `${int(round(value))} bpm`;
  return hours(value);
}

function formatRange(kind: HealthMarkerKind, low: number, high: number): string {
  return kind === "sleep" ? `${hours(low)}–${hours(high)}` : `${int(round(low))}–${formatMarkerValue(kind, high)}`;
}

/** The side of normal that signals strain: low HRV, raised resting HR, short sleep (under seven hours counts too). */
export function isStrain(marker: HealthMarker): boolean {
  if (marker.kind === "hrv") return marker.status === "low";
  if (marker.kind === "restingHeartRate") return marker.status === "high";
  return marker.status === "low" || marker.value < ENOUGH_SLEEP_HOURS;
}

/** "48 ms, normal 52–61"; sleep adds "3 short nights" when they run together. */
export function markerDetail(marker: HealthMarker): string {
  const nights = (marker.shortNights ?? 0) > 1 ? `, ${marker.shortNights} short nights` : "";
  return `${formatMarkerValue(marker.kind, marker.value)}, normal ${formatRange(marker.kind, marker.normalLow, marker.normalHigh)}${nights}`;
}

export function markerStatusText(marker: HealthMarker): string {
  return marker.status === "low" ? "below normal" : marker.status === "high" ? "above normal" : "normal";
}

/** The named sources that wrote HRV, latest first: what the rider can pick from. */
export function hrvSources(readings: HealthReadings): string[] {
  const latest = new Map<string, Instant>();
  for (const s of readings.hrv) {
    if (s.source === undefined) continue;
    const prev = latest.get(s.source);
    if (prev === undefined || s.date > prev) latest.set(s.source, s.date);
  }
  // Latest first, ties by name: Swift's `($0.value, $1.key) > ($1.value, $0.key)`.
  return sortedBy([...latest.entries()], (a, b) => a[1] > b[1] || (a[1] === b[1] && a[0] < b[0]))
    .map(([k]) => k);
}

/** One source's HRV only: the rider's pick when it has readings, else the source with the latest reading. */
export function preferredHRVSource(readings: HealthReadings, picked?: string): string | undefined {
  const samples = readings.hrv.filter((s) => s.value > 0);
  if (picked !== undefined && samples.some((s) => s.source === picked)) return picked;
  return maxBy(samples, (a, b) => a.date < b.date)?.source;
}

/** One value per day, keyed by days before today; HRV keeps the night and morning when there are any. */
function daily(samples: readonly HealthSample[], index: (d: Instant) => number, hourOfDay?: (d: Instant) => number): Map<number, number> {
  const groups = new Map<number, HealthSample[]>();
  for (const s of samples) {
    const k = index(s.date);
    const g = groups.get(k);
    if (g) g.push(s);
    else groups.set(k, [s]);
  }
  const out = new Map<number, number>();
  for (const [k, day] of groups) {
    const rested = hourOfDay ? day.filter((s) => hourOfDay(s.date) < 10) : [];
    const pick = rested.length === 0 ? day : rested;
    let total = 0;
    for (const s of pick) total += s.value;
    out.set(k, total / pick.length);
  }
  return out;
}

function mean(values: readonly number[]): number {
  let total = 0;
  for (const v of values) total += v;
  return total / Math.max(values.length, 1);
}

function sd(values: readonly number[]): number {
  if (values.length <= 1) return 0;
  const m = mean(values);
  let total = 0;
  for (const v of values) total += (v - m) * (v - m);
  return Math.sqrt(total / (values.length - 1));
}

/** The values whose day index falls in [from, to), oldest-index order (Swift sorts by key). */
function window(days: Map<number, number>, from: number, to: number): number[] {
  return [...days.entries()].filter(([k]) => k >= from && k < to).sort((a, b) => a[0] - b[0]).map(([, v]) => v);
}

function compare(days: Map<number, number>, band: number, floor: number, kind: HealthMarkerKind, map: (x: number) => number): HealthReading {
  const recent = window(days, 0, HEALTH_RECENT_DAYS);
  const base = window(days, HEALTH_RECENT_DAYS, HEALTH_RECENT_DAYS + HEALTH_BASELINE_DAYS);
  if (days.size === 0) return { state: "noData" };
  if (base.length < HEALTH_MINIMUM_BASELINE_DAYS) return { state: "learning", days: base.length + recent.length };
  if (recent.length < HEALTH_MINIMUM_RECENT_DAYS) return { state: "notRecent" };
  const value = mean(recent);
  const center = mean(base);
  const spread = Math.max(sd(base) * band, floor);
  const status = value < center - spread ? "low" : value > center + spread ? "high" : "normal";
  return {
    state: "ready",
    marker: { kind, value: map(value), normalLow: map(center - spread), normalHigh: map(center + spread), status },
  };
}

function sleep(nights: readonly SleepNight[], index: (d: Instant) => number): HealthReading {
  const byDay = new Map<number, SleepNight[]>();
  for (const n of nights) {
    if (!(n.asleep > 0)) continue;
    const k = index(n.date);
    const g = byDay.get(k);
    if (g) g.push(n);
    else byDay.set(k, [n]);
  }
  if (byDay.size === 0) return { state: "noData" };
  const hoursByDay = new Map<number, number>();
  for (const [k, g] of byDay) {
    let total = 0;
    for (const n of g) total += n.asleep;
    hoursByDay.set(k, total / 3600);
  }
  const base = window(hoursByDay, HEALTH_RECENT_DAYS, HEALTH_RECENT_DAYS + HEALTH_BASELINE_DAYS);
  if (base.length < HEALTH_MINIMUM_BASELINE_DAYS) return { state: "learning", days: hoursByDay.size };
  const lastNight = hoursByDay.get(0);
  const night = byDay.get(0);
  if (lastNight === undefined || night === undefined) return { state: "notRecent" };
  const center = mean(base);
  const spread = Math.max(sd(base) * SLEEP_BAND, SLEEP_FLOOR);
  const short = lastNight < center - spread || lastNight <= SHORT_SLEEP_HOURS;
  const status = short ? "low" : lastNight > center + spread ? "high" : "normal";
  let run = 0;
  while ((hoursByDay.get(run) ?? Infinity) < ENOUGH_SLEEP_HOURS) run++;
  const stage = (key: "deep" | "rem"): number | undefined => {
    const parts = night.map((n) => n[key]).filter((x): x is number => x !== undefined);
    if (parts.length === 0) return undefined;
    let total = 0;
    for (const p of parts) total += p;
    return total / 3600;
  };
  const marker: HealthMarker = { kind: "sleep", value: lastNight, normalLow: center - spread, normalHigh: center + spread, status };
  const deep = stage("deep");
  const rem = stage("rem");
  if (deep !== undefined) marker.deep = deep;
  if (rem !== undefined) marker.rem = rem;
  if (run > 0) marker.shortNights = run;
  return { state: "ready", marker };
}

/**
 * Each marker today: HRV and resting HR as a 7-day mean, sleep as last night, against the four weeks before. `excluding`
 * names days (`YYYY-MM-DD`) the rider marked sick, injured or away, left out of the baseline; `hrvSource` is the rider's pick.
 */
export function assessHealth(
  ctx: EngineContext,
  readings: HealthReadings,
  date: Instant,
  excluding: ReadonlySet<DayString> = new Set(),
  hrvSource?: string,
): Record<HealthMarkerKind, HealthReading> {
  const today = ctx.cal.startOfDay(date);
  const days = (d: Instant) => ctx.cal.daysBetween(d, today);
  // Excluded days older than the recent week get an index past both windows.
  const index = (d: Instant) => {
    const offset = days(d);
    return offset >= HEALTH_RECENT_DAYS && excluding.has(ctx.cal.day(d)) ? Number.MAX_SAFE_INTEGER : offset;
  };
  const source = preferredHRVSource(readings, hrvSource);
  const samples = readings.hrv.filter((s) => s.value > 0 && s.source === source);
  const hrv = daily(samples, index, (d) => ctx.cal.hour(d));
  const resting = daily(readings.restingHeartRate.filter((s) => s.value > 0), index);
  // HRV is log-normal, so it's averaged and ranged as ln(SDNN).
  const logged = new Map([...hrv.entries()].map(([k, v]) => [k, Math.log(v)] as const));
  const hrvReading = compare(logged, HRV_BAND, HRV_FLOOR, "hrv", Math.exp);
  if (hrvReading.state === "ready" && source !== undefined) hrvReading.marker.source = source;
  return {
    hrv: hrvReading,
    restingHeartRate: compare(resting, RESTING_BAND, RESTING_FLOOR, "restingHeartRate", (x) => x),
    sleep: sleep(readings.sleep, index),
  };
}

/** The markers ready to count today, in kind order. */
export function healthMarkers(
  ctx: EngineContext,
  readings: HealthReadings,
  date: Instant,
  excluding: ReadonlySet<DayString> = new Set(),
  hrvSource?: string,
): HealthMarker[] {
  const assessed = assessHealth(ctx, readings, date, excluding, hrvSource);
  return HEALTH_MARKER_KINDS.flatMap((k) => {
    const r = assessed[k];
    return r.state === "ready" ? [r.marker] : [];
  });
}

/** The markers the iPhone synced for that day. */
export function healthMarkersOn(ctx: EngineContext, profile: Pick<AthleteProfile, "health">, date: Instant): HealthMarker[] {
  return profile.health?.[ctx.cal.day(date)] ?? [];
}

function canonical(value: unknown): string {
  return JSON.stringify(value, (_, v) =>
    v && typeof v === "object" && !Array.isArray(v) ? Object.fromEntries(Object.keys(v).sort().map((k) => [k, v[k]])) : v,
  );
}

/** Records the day's markers and drops days older than two weeks; no markers clears the day. `changed` is false when nothing did. */
export function recordHealth<P extends Pick<AthleteProfile, "health">>(
  ctx: EngineContext,
  profile: P,
  markers: HealthMarker[],
  date: Instant,
): { profile: P; changed: boolean } {
  const day = ctx.cal.day(date);
  const cutoff = ctx.cal.day(ctx.cal.addDays(date, -14));
  const all: Record<DayString, HealthMarker[]> = {};
  for (const [k, v] of Object.entries(profile.health ?? {})) if (k >= cutoff) all[k] = v;
  if (markers.length === 0) delete all[day];
  else all[day] = markers;
  const next = Object.keys(all).length === 0 ? undefined : all;
  if (canonical(next ?? null) === canonical(profile.health ?? null)) return { profile, changed: false };
  const out = { ...profile };
  if (next === undefined) delete out.health;
  else out.health = next;
  return { profile: out, changed: true };
}

/** One marker's last week as the Mac sees it, oldest day first; a day without a summary has no marker. */
export interface SyncedHealthWeek {
  kind: HealthMarkerKind;
  days: { day: Instant; marker?: HealthMarker }[];
}

export interface SyncedHealth {
  /** The last day anything arrived from the iPhone. */
  lastSynced?: Instant;
  weeks: SyncedHealthWeek[];
}

export const SYNCED_HEALTH_DAYS = 7;

export function syncedHealth(ctx: EngineContext, profile: Pick<AthleteProfile, "health">, today: Instant): SyncedHealth {
  const start = ctx.cal.startOfDay(today);
  const days: Instant[] = [];
  for (let back = SYNCED_HEALTH_DAYS - 1; back >= 0; back--) days.push(ctx.cal.addDays(start, -back));
  const weeks = HEALTH_MARKER_KINDS.map((kind) => ({
    kind,
    days: days.map((day) => {
      const marker = healthMarkersOn(ctx, profile, day).find((m) => m.kind === kind);
      return marker ? { day, marker } : { day };
    }),
  }));
  const keys = Object.entries(profile.health ?? {}).filter(([, v]) => v.length > 0).map(([k]) => k).sort();
  const last = keys[keys.length - 1];
  const out: SyncedHealth = { weeks };
  if (last !== undefined) {
    const parts = last.split("-").map(Number);
    if (parts.length === 3 && parts.every(Number.isInteger)) out.lastSynced = ctx.cal.dayStart(last);
  }
  return out;
}

export function syncedWeekLatest(week: SyncedHealthWeek): { day: Instant; marker: HealthMarker } | undefined {
  for (let i = week.days.length - 1; i >= 0; i--) {
    const d = week.days[i]!;
    if (d.marker) return { day: d.day, marker: d.marker };
  }
  return undefined;
}

export const syncedWeekStrainDays = (week: SyncedHealthWeek): number => week.days.filter((d) => d.marker && isStrain(d.marker)).length;
export const syncedWeekSyncedDays = (week: SyncedHealthWeek): number => week.days.filter((d) => d.marker).length;

/** Whether today's summary has arrived, which readiness scores. */
export function syncedHealthIsCurrent(ctx: EngineContext, synced: SyncedHealth, today: Instant): boolean {
  return synced.lastSynced !== undefined && ctx.cal.isSameDay(synced.lastSynced, today);
}
