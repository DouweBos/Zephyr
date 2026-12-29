import type { Change, PlannedSession } from "@zephyr/api";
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
