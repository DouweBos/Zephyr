// Planned sessions as calendar events, title, notes and times worked out here, so the apps only write them to their
// calendar (EventKit on the Mac and iPhone).
import type { Instant } from "../core/calendar";
import type { EngineContext } from "../core/context";
import type { Activity, Equipment, PlannedSession, RideVariant, StrengthPhase, TrainingPlan, WeekdayMap, WorkoutTemplate } from "../core/models";
import { round } from "../core/swift";
import { stepWatts, templateBreakdown } from "../library/breakdown";
import { isRideKind, sortByDate, templateIdOf, variantOf } from "../planning/plan";

export interface PlanCalendarEvent {
  sessionId: string;
  title: string;
  /** The session's day, `YYYY-MM-DD`. */
  day: string;
  notes: string;
  minutes: number;
  /** When a timed block starts, at the rider's training time for the day; null is all day. */
  start: Instant | null;
}

const PHASE_TITLES: Record<StrengthPhase, string> = { foundation: "Foundation", maintenance: "Maintenance", mobility: "Mobility" };
const VARIANT_TITLES: Record<RideVariant, string> = { outdoor: "Outdoor", indoor: "Indoor" };

/** `Format.clock`: 1:02:15, or 45:10 under an hour. */
function clock(seconds: number): string {
  const total = Math.max(0, Math.floor(seconds));
  const h = Math.floor(total / 3600);
  const m = Math.floor((total % 3600) / 60);
  const s = total % 60;
  const two = (n: number) => String(n).padStart(2, "0");
  return h > 0 ? `${h}:${two(m)}:${two(s)}` : `${m}:${two(s)}`;
}

const tssText = (value: number) => `${round(value)} TSS`;

function length(seconds: number): string {
  if (seconds % 60 === 0) return `${seconds / 60} min`;
  return seconds < 60 ? `${seconds} s` : `${Math.floor(seconds / 60)} min ${seconds % 60} s`;
}

/** "Done: 1:02:15 · 78 TSS · 215 W avg · 142 bpm avg · 31.4 km", from what the activity recorded. */
export function doneLine(activity: Activity | undefined): string {
  if (!activity) return "Done.";
  const parts = [clock(activity.durationSec)];
  if (activity.tss !== undefined) parts.push(tssText(activity.tss));
  if (activity.avgPower !== undefined) parts.push(`${round(activity.avgPower)} W avg`);
  if (activity.normalizedPower !== undefined) parts.push(`${round(activity.normalizedPower)} W NP`);
  if (activity.avgHeartRate !== undefined) parts.push(`${round(activity.avgHeartRate)} bpm avg`);
  if (activity.distanceM !== undefined && activity.distanceM > 0) parts.push(`${(activity.distanceM / 1000).toFixed(1)} km`);
  return `Done: ${parts.join(" · ")}`;
}

/** The work steps, repeats folded, with watts at the rider's FTP: at most four lines. */
function mainEfforts(template: WorkoutTemplate, variant: RideVariant, ftp: number): string[] {
  const lines: string[] = [];
  for (const block of templateBreakdown(template, variant)) {
    const step = block.steps.find((s) => s.kind === "interval" || (s.kind === "steady" && s.zone.index >= 3));
    if (!step) continue;
    const watts = stepWatts(step, ftp);
    const target = step.allOut ? "all out" : step.freeRide ? "as you like" : watts ? (watts[0] === watts[1] ? `${watts[0]} W` : `${watts[0]}–${watts[1]} W`) : step.zone.name;
    const each = length(step.durationSec);
    lines.push(block.repeats > 1 ? `${block.repeats} × ${each} at ${target}` : `${each} at ${target}`);
  }
  return lines.slice(0, 4);
}

export function calendarNotes(ctx: EngineContext, session: PlannedSession, ftp: number, equipment: Equipment): string {
  const lines: string[] = [];
  const id = templateIdOf(session.kind);
  const facts = (category: string) => [`${session.durationMinutes} min`, tssText(session.plannedTSS), category].join(" · ");
  if (isRideKind(session.kind)) {
    const ride = ctx.lib.template(id);
    const variant = variantOf(session.kind) ?? "outdoor";
    if (ride) lines.push(ride.summary);
    lines.push(facts(VARIANT_TITLES[variant]));
    const efforts = ride ? mainEfforts(ride, variant, ftp) : [];
    if (efforts.length > 0) lines.push(`Main efforts:\n${efforts.map((e) => `• ${e}`).join("\n")}`);
  } else {
    const strength = ctx.lib.strengthSession(id);
    if (strength) {
      lines.push(strength.summary);
      lines.push(facts(`Strength · ${PHASE_TITLES[strength.phase]}`));
      const exercises = strength.exercises.map((item) => {
        const exercise = ctx.lib.exercise(item.exerciseID);
        const name = exercise ? (exercise.variants[equipment] ?? exercise.variants.none)?.name ?? item.exerciseID : item.exerciseID;
        return `• ${name} ${item.sets} × ${item.reps}${item.isTimed ? " s" : ""}`;
      });
      if (exercises.length > 0) lines.push(`Exercises:\n${exercises.join("\n")}`);
    } else {
      lines.push(facts("Strength"));
    }
  }
  lines.push("Planned by Zephyr, which keeps this event up to date with your plan.");
  return lines.filter((l) => l !== "").join("\n\n");
}

function sessionTitle(ctx: EngineContext, session: PlannedSession): string {
  const id = templateIdOf(session.kind);
  return (isRideKind(session.kind) ? ctx.lib.template(id)?.name : ctx.lib.strengthSession(id)?.name) ?? "Session";
}

/**
 * Every session from today on that isn't skipped. A day with a training time gets timed blocks one after another (rides
 * before strength); a finished session says it's done with its ride's numbers.
 */
export function calendarEvents(
  ctx: EngineContext,
  plan: TrainingPlan,
  ftp: number,
  equipment: Equipment,
  times: WeekdayMap<number> | undefined,
  activities: readonly Activity[],
): PlanCalendarEvent[] {
  const cal = ctx.cal;
  const today = cal.startOfDay(ctx.now);
  const byId = new Map(activities.map((a) => [a.id, a] as const));
  const sessions = plan.weeks.flatMap((w) => w.sessions).filter((s) => cal.startOfDay(s.date) >= today && s.status !== "skipped");
  const order = (s: PlannedSession) => `${cal.day(s.date)}|${isRideKind(s.kind) ? 0 : 1}|${s.id}`;
  sessions.sort((a, b) => (order(a) < order(b) ? -1 : order(a) > order(b) ? 1 : 0));
  sortByDate(sessions, (s) => cal.startOfDay(s.date));
  const next = new Map<string, Instant>();
  return sessions.map((session) => {
    const done = session.status === "completed";
    const activity = session.activityID ? byId.get(session.activityID) : undefined;
    let notes = calendarNotes(ctx, session, ftp, equipment);
    if (done) notes = `${doneLine(activity)}\n\n${notes}`;
    const minutes = done ? (activity ? Math.floor(activity.durationSec / 60) : session.durationMinutes) : session.durationMinutes;
    const day = cal.day(session.date);
    const minute = times?.[String(cal.weekday(session.date)) as keyof WeekdayMap<number>];
    let start: Instant | null = null;
    if (minute !== undefined) {
      start = next.get(day) ?? cal.setTime(session.date, Math.floor(minute / 60), minute % 60);
      next.set(day, cal.addHours(start, minutes / 60));
    }
    const title = sessionTitle(ctx, session);
    return { sessionId: session.id, title: done ? `Done: ${title}` : title, day, notes, minutes, start };
  });
}
