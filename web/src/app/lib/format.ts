// Numbers as the apps print them: whole watts and load, hours and minutes, tabular in the CSS.

export function minutes(total: number): string {
  const m = Math.round(total);
  if (m < 60) return `${m} min`;
  const h = Math.floor(m / 60);
  const rest = m % 60;
  return rest === 0 ? `${h} h` : `${h} h ${rest} min`;
}

export function clock(seconds: number): string {
  const s = Math.round(seconds);
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  const sec = s % 60;
  return h > 0 ? `${h}:${String(m).padStart(2, "0")}:${String(sec).padStart(2, "0")}` : `${m}:${String(sec).padStart(2, "0")}`;
}

export function hours(seconds: number): string {
  return `${(seconds / 3600).toFixed(seconds >= 36_000 ? 0 : 1)} h`;
}

export const watts = (w: number) => `${Math.round(w)} W`;
export const load = (tss: number) => `${Math.round(tss)} TSS`;
export const km = (m: number) => `${(m / 1000).toFixed(m >= 100_000 ? 0 : 1)} km`;

/** A duration key from a power curve (`"300"`) as "5 min". */
export function durationLabel(seconds: number): string {
  if (seconds < 60) return `${seconds} s`;
  if (seconds < 3600) return `${Math.round(seconds / 60)} min`;
  return `${(seconds / 3600).toFixed(seconds % 3600 === 0 ? 0 : 1)} h`;
}

export const FOCUS_TITLES: Record<string, string> = {
  gettingStarted: "Get started",
  comeback: "Get back into it",
  allRound: "All-round",
  climbing: "Climbing",
  sprint: "Sprint",
  endurance: "Endurance",
};

export const FOCUS_SUMMARIES: Record<string, string> = {
  gettingStarted: "New to structured training: mostly easy riding, one steady session a week.",
  comeback: "Back after a break: rebuild the base, then bring the hard sessions back.",
  allRound: "A bit of everything: threshold, VO2max and long rides.",
  climbing: "Long sustained efforts around threshold and sweet spot.",
  sprint: "Short, maximal efforts on top of a solid base.",
  endurance: "Long rides, tempo and fatigue resistance.",
};

/** The sample plans' order: the two on-ramps first. */
export const FOCUS_ORDER = ["gettingStarted", "comeback", "allRound", "climbing", "sprint", "endurance"] as const;

export const PHASE_TITLES: Record<string, string> = { base: "Base", build: "Build", recovery: "Recovery" };
