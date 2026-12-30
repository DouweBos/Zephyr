import type { Change, PlannedSession, PlanWeek } from "@zephyr/api";
import { TrainingCalendar, type TrainingPlan } from "@zephyr/engine";
import type { Env } from "../env";

export async function latestRevision(env: Env, userId: string): Promise<{ revision: number; engineVersion: string | null }> {
  const row = await env.DB.prepare(
    "SELECT revision, engine_version FROM plan_revisions WHERE user_id = ? ORDER BY revision DESC LIMIT 1",
  )
    .bind(userId)
    .first<{ revision: number; engine_version: string }>();
  return row ? { revision: row.revision, engineVersion: row.engine_version } : { revision: 0, engineVersion: null };
}

export async function sessionsBetween(env: Env, userId: string, from: string, to: string): Promise<PlannedSession[]> {
  const { results } = await env.DB.prepare(
    "SELECT id, day, session FROM plan_sessions WHERE user_id = ? AND day >= ? AND day <= ? ORDER BY day, id",
  )
    .bind(userId, from, to)
    .all<{ id: string; day: string; session: string }>();
  return results.map((r) => ({ id: r.id, date: r.day, session: JSON.parse(r.session) }));
}

/** A row in the changes cursor, batched with the write it describes. */
export function changeStatement(env: Env, userId: string, kind: Change["kind"], id: string, at: number): D1PreparedStatement {
  return env.DB.prepare("INSERT INTO changes (user_id, kind, id, at) VALUES (?, ?, ?, ?)").bind(userId, kind, id, at);
}

/** The stored plan's weeks that overlap `from`–`to`, as days in the rider's time zone and without their sessions. */
export async function weeksBetween(env: Env, userId: string, from: string, to: string): Promise<PlanWeek[]> {
  const [planRow, zoneRow] = await Promise.all([
    env.DB.prepare("SELECT plan FROM plan_state WHERE user_id = ?").bind(userId).first<{ plan: string }>(),
    env.DB.prepare("SELECT value FROM profile_fields WHERE user_id = ? AND field = 'timeZone'").bind(userId).first<{ value: string }>(),
  ]);
  if (!planRow) return [];
  let cal: TrainingCalendar;
  try {
    cal = new TrainingCalendar(zoneRow ? (JSON.parse(zoneRow.value) as string) : "UTC");
  } catch {
    cal = new TrainingCalendar("UTC");
  }
  return (JSON.parse(planRow.plan) as TrainingPlan).weeks
    .map((w) => ({
      start: cal.day(w.start),
      phase: w.phase,
      cycle: w.cycle,
      weekInCycle: w.weekInCycle,
      targetTSS: w.targetTSS,
      ...(w.nudgeNotes && w.nudgeNotes.length > 0 ? { nudgeNotes: w.nudgeNotes } : {}),
    }))
    .filter((w) => w.start <= to && cal.day(cal.addDays(cal.dayStart(w.start), 6)) >= from);
}

/** The engine's whole plan at the latest revision; null before onboarding. */
export async function planState(env: Env, userId: string): Promise<unknown> {
  const row = await env.DB.prepare("SELECT plan FROM plan_state WHERE user_id = ?").bind(userId).first<{ plan: string }>();
  return row ? JSON.parse(row.plan) : null;
}

/** The whole plan a revision left, while Undo can still reach it; null past that or before the first. */
export async function planAtRevision(env: Env, userId: string, revision: number): Promise<TrainingPlan | null> {
  const row = await env.DB.prepare("SELECT plan FROM plan_revisions WHERE user_id = ? AND revision = ?")
    .bind(userId, revision)
    .first<{ plan: string | null }>();
  return row?.plan ? (JSON.parse(row.plan) as TrainingPlan) : null;
}
