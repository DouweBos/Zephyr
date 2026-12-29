import type { Ctx } from "./context";
import { HttpError, isRecord, json, readJson } from "./http";

export type SyncKind = "settings" | "plan" | "workout" | "strength" | "customWorkout";

export interface SyncRecord {
  kind: SyncKind;
  id: string;
  updatedAt: number;
  deleted: boolean;
  payload: unknown;
}

export const MAX_SYNC_RECORDS = 500;
const MAX_SYNC_BYTES = 16 * 1024 * 1024;
/** Pull cursors overlap so a push stamped before a pull but committed after it is still seen next time. */
export const CURSOR_OVERLAP_MS = 30_000;

interface KindSpec {
  table: string;
  /** Extra indexed columns pulled out of the payload. */
  extras: { column: string; field: string }[];
}

const KINDS: Record<SyncKind, KindSpec> = {
  settings: { table: "settings", extras: [] },
  plan: { table: "plans", extras: [] },
  workout: {
    table: "completed_workouts",
    extras: [
      { column: "started_at", field: "startDate" },
      { column: "source", field: "source" },
    ],
  },
  strength: { table: "strength_logs", extras: [{ column: "performed_at", field: "performedAt" }] },
  customWorkout: { table: "custom_workouts", extras: [] },
};

function parseRecord(raw: unknown): SyncRecord {
  if (!isRecord(raw)) throw new HttpError("bad_request");
  const { kind, id, updatedAt, deleted } = raw;
  if (typeof kind !== "string" || !(kind in KINDS)) throw new HttpError("bad_request");
  if (typeof id !== "string" || id.length === 0 || id.length > 200) throw new HttpError("bad_request");
  if (typeof updatedAt !== "number" || !Number.isFinite(updatedAt)) throw new HttpError("bad_request");
  if (typeof deleted !== "boolean") throw new HttpError("bad_request");
  const payload = deleted ? null : (raw.payload ?? null);
  return { kind: kind as SyncKind, id: kind === "settings" ? "settings" : id, updatedAt, deleted, payload };
}

function extraValue(payload: unknown, field: string): string | null {
  if (!isRecord(payload)) return null;
  const v = payload[field];
  return typeof v === "string" || typeof v === "number" ? String(v) : null;
}

function upsert(db: D1Database, userId: string, rec: SyncRecord, now: number): D1PreparedStatement {
  const spec = KINDS[rec.kind];
  const payload = rec.payload === null ? null : JSON.stringify(rec.payload);
  const deleted = rec.deleted ? 1 : 0;
  // A tombstone keeps previously extracted columns so `GET` still returns a stable row.
  const extraCols = rec.deleted ? [] : spec.extras;
  const extraVals = extraCols.map((e) => extraValue(rec.payload, e.field));
  const keyCols = rec.kind === "settings" ? ["user_id"] : ["user_id", "id"];
  const keyVals = rec.kind === "settings" ? [userId] : [userId, rec.id];
  const cols = [...keyCols, "payload", "updated_at", "server_updated_at", "deleted", ...extraCols.map((e) => e.column)];
  const sets = ["payload", "updated_at", "server_updated_at", "deleted", ...extraCols.map((e) => e.column)]
    .map((c) => `${c} = excluded.${c}`)
    .join(", ");
  const sql =
    `INSERT INTO ${spec.table} (${cols.join(", ")}) VALUES (${cols.map(() => "?").join(", ")}) ` +
    `ON CONFLICT(${keyCols.join(", ")}) DO UPDATE SET ${sets} WHERE excluded.updated_at > ${spec.table}.updated_at`;
  return db.prepare(sql).bind(...keyVals, payload, rec.updatedAt, now, deleted, ...extraVals);
}

export async function putSync(ctx: Ctx): Promise<Response> {
  const body = await readJson(ctx.request, MAX_SYNC_BYTES);
  if (!isRecord(body) || !Array.isArray(body.records)) throw new HttpError("bad_request");
  if (body.records.length > MAX_SYNC_RECORDS) throw new HttpError("too_large");
  const records = body.records.map(parseRecord);
  let accepted = 0;
  if (records.length) {
    const results = await ctx.env.DB.batch(records.map((r) => upsert(ctx.env.DB, ctx.userId, r, ctx.now)));
    for (const r of results) accepted += Number(r.meta?.changes ?? 0);
  }
  return json({ accepted, now: ctx.now });
}

interface Row {
  id: string;
  payload: string | null;
  updated_at: number;
  server_updated_at: number;
  deleted: number;
}

export async function getSync(ctx: Ctx): Promise<Response> {
  const sinceRaw = ctx.url.searchParams.get("since") ?? "0";
  const since = Number(sinceRaw);
  if (!Number.isFinite(since)) throw new HttpError("bad_request");
  const records: (SyncRecord & { serverAt: number })[] = [];
  for (const [kind, spec] of Object.entries(KINDS) as [SyncKind, KindSpec][]) {
    const idCol = kind === "settings" ? "'settings' AS id" : "id";
    const { results } = await ctx.env.DB.prepare(
      `SELECT ${idCol}, payload, updated_at, server_updated_at, deleted FROM ${spec.table} WHERE user_id = ? AND server_updated_at > ?`,
    )
      .bind(ctx.userId, since)
      .all<Row>();
    for (const row of results) {
      records.push({
        kind,
        id: row.id,
        updatedAt: row.updated_at,
        deleted: row.deleted === 1,
        payload: row.deleted === 1 || row.payload === null ? null : JSON.parse(row.payload),
        serverAt: row.server_updated_at,
      });
    }
  }
  records.sort((a, b) => a.serverAt - b.serverAt);
  return json({
    records: records.map(({ serverAt: _, ...r }) => r),
    now: ctx.now - CURSOR_OVERLAP_MS,
  });
}
