import type { Ctx } from "./context";
import { HttpError, isRecord, json } from "./http";

/** An island file: its height and cover grids packed, a long climb's a few megabytes at most. */
export const MAX_ROUTE_BYTES = 16 * 1024 * 1024;
const ID_PATTERN = /^[A-Za-z0-9_-]{1,128}$/;

function routeId(ctx: Ctx): string {
  const id = decodeURIComponent(ctx.params[0]);
  if (!ID_PATTERN.test(id)) throw new HttpError("bad_request");
  return id;
}

/** Islands live beside the rider's FIT files in the same private bucket. */
function routeKey(userId: string, id: string): string {
  return `users/${userId}/routes/${id}.json`;
}

function stamp(ctx: Ctx): number {
  const updatedAt = Number(ctx.url.searchParams.get("updatedAt"));
  if (!Number.isFinite(updatedAt) || updatedAt <= 0) throw new HttpError("bad_request");
  return updatedAt;
}

async function current(ctx: Ctx, id: string): Promise<number | null> {
  const row = await ctx.env.DB.prepare("SELECT updated_at FROM imported_routes WHERE user_id = ? AND id = ?")
    .bind(ctx.userId, id)
    .first<{ updated_at: number }>();
  return row?.updated_at ?? null;
}

/** Every route in the account, deleted ones as tombstones, so each Mac adds and removes the same. */
export async function listRoutes(ctx: Ctx): Promise<Response> {
  const { results } = await ctx.env.DB.prepare(
    "SELECT id, name, updated_at, deleted FROM imported_routes WHERE user_id = ? ORDER BY updated_at",
  )
    .bind(ctx.userId)
    .all<{ id: string; name: string; updated_at: number; deleted: number }>();
  return json({
    routes: results.map((r) => ({ id: r.id, name: r.name, updatedAt: r.updated_at, deleted: r.deleted === 1 })),
  });
}

/** Stores an island file, last write wins by the client's `updatedAt`. */
export async function putRoute(ctx: Ctx): Promise<Response> {
  const id = routeId(ctx);
  const updatedAt = stamp(ctx);
  const declared = Number(ctx.request.headers.get("content-length") ?? "0");
  if (declared > MAX_ROUTE_BYTES) throw new HttpError("too_large");
  const body = await ctx.request.arrayBuffer();
  if (body.byteLength > MAX_ROUTE_BYTES) throw new HttpError("too_large");
  let island: unknown;
  try {
    island = JSON.parse(new TextDecoder().decode(body));
  } catch {
    throw new HttpError("bad_request");
  }
  if (!isRecord(island) || island.id !== id || typeof island.name !== "string") throw new HttpError("bad_request");
  const existing = await current(ctx, id);
  if (existing !== null && existing >= updatedAt) return json({ accepted: false });
  await ctx.env.FIT.put(routeKey(ctx.userId, id), body, { httpMetadata: { contentType: "application/json" } });
  await ctx.env.DB.prepare(
    "INSERT INTO imported_routes (user_id, id, name, updated_at, deleted) VALUES (?, ?, ?, ?, 0) " +
      "ON CONFLICT(user_id, id) DO UPDATE SET name = excluded.name, updated_at = excluded.updated_at, deleted = 0",
  )
    .bind(ctx.userId, id, island.name.slice(0, 200), updatedAt)
    .run();
  return json({ accepted: true });
}

export async function getRoute(ctx: Ctx): Promise<Response> {
  const id = routeId(ctx);
  const obj = await ctx.env.FIT.get(routeKey(ctx.userId, id));
  if (!obj) throw new HttpError("not_found");
  return new Response(obj.body, { headers: { "content-type": "application/json", "cache-control": "private, no-store" } });
}

/** Leaves a tombstone, so the rider's other Macs take the route away too, and drops the file. */
export async function deleteRoute(ctx: Ctx): Promise<Response> {
  const id = routeId(ctx);
  const updatedAt = stamp(ctx);
  const existing = await current(ctx, id);
  if (existing !== null && existing >= updatedAt) return json({ accepted: false });
  await ctx.env.DB.prepare(
    "INSERT INTO imported_routes (user_id, id, name, updated_at, deleted) VALUES (?, ?, '', ?, 1) " +
      "ON CONFLICT(user_id, id) DO UPDATE SET updated_at = excluded.updated_at, deleted = 1",
  )
    .bind(ctx.userId, id, updatedAt)
    .run();
  await ctx.env.FIT.delete(routeKey(ctx.userId, id));
  return json({ accepted: true });
}
