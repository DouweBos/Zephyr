// The rider's own workouts: saved in workout notation, imported from files and previewed, all through the engine.
import { type CustomWorkoutView, CustomWorkoutBody, SwapPreviewRequest, WorkoutPreviewRequest, type WorkoutImportView } from "@zephyr/api";
import {
  blocksNotation,
  type CustomWorkout,
  customSwapPreview,
  customTemplate,
  importContextFor,
  importedCustomWorkout,
  importWorkout,
  previewWorkout,
  servedWorkout,
  swapWarningMessage,
  type WorkoutBlock,
  WorkoutImportError,
} from "@zephyr/engine";
import type { Ctx } from "../context";
import { HttpError, json, readJson } from "../http";
import { sendToRiderLock } from "../riderLock";
import { derive, loadCustomWorkouts, loadRider, nowInstant } from "./state";
import { changeStatement } from "./store";

const ID = /^custom-[A-Za-z0-9-]{1,80}$/;
const MAX_IMPORT_BYTES = 2 * 1024 * 1024;

/** A refusal with the sentence the builder shows. */
const refused = (reason: string) => json({ error: "bad_request", reason }, 400);

function workoutId(ctx: Ctx): string {
  const id = ctx.params[0];
  if (!ID.test(id)) throw new HttpError("bad_request");
  return id;
}

/** The workout with its expansion, which every client reads instead of parsing the notation. */
function withTemplate(workout: CustomWorkout): CustomWorkoutView {
  const template = customTemplate(workout);
  return { ...workout, template: template ? servedWorkout(template, workout.notation) : null };
}

export async function listWorkouts(ctx: Ctx): Promise<Response> {
  return json({ workouts: (await loadCustomWorkouts(ctx.env, ctx.userId)).map(withTemplate) });
}

export async function getWorkout(ctx: Ctx): Promise<Response> {
  const id = workoutId(ctx);
  const row = await ctx.env.DB.prepare("SELECT payload FROM custom_workouts WHERE user_id = ? AND id = ? AND deleted = 0")
    .bind(ctx.userId, id)
    .first<{ payload: string }>();
  if (!row) throw new HttpError("not_found");
  return json(withTemplate(JSON.parse(row.payload) as CustomWorkout));
}

/** Saves only a workout whose notation the engine can ride. */
export async function putWorkout(ctx: Ctx): Promise<Response> {
  const id = workoutId(ctx);
  const body = CustomWorkoutBody.safeParse(await readJson(ctx.request));
  if (!body.success) throw new HttpError("bad_request");
  const workout: CustomWorkout = { id, ...body.data, updatedAt: nowInstant(ctx.now) };
  if (!customTemplate(workout)) return refused("The workout has no steps the player can ride.");
  await ctx.env.DB.batch([
    ctx.env.DB.prepare(
      `INSERT INTO custom_workouts (user_id, id, payload, updated_at, server_updated_at, deleted) VALUES (?, ?, ?, ?, ?, 0)
       ON CONFLICT(user_id, id) DO UPDATE SET payload = excluded.payload, updated_at = excluded.updated_at,
         server_updated_at = excluded.server_updated_at, deleted = 0`,
    ).bind(ctx.userId, id, JSON.stringify(workout), ctx.now, ctx.now),
    changeStatement(ctx.env, ctx.userId, "workout", id, ctx.now),
  ]);
  await sendToRiderLock(ctx.env, ctx.userId, { kind: "customWorkout", id, deleted: false }, "action");
  return json(withTemplate(workout));
}

/** A tombstone, as the record sync keeps them. */
export async function deleteWorkout(ctx: Ctx): Promise<Response> {
  const id = workoutId(ctx);
  await ctx.env.DB.batch([
    ctx.env.DB.prepare(
      "UPDATE custom_workouts SET payload = NULL, deleted = 1, updated_at = ?, server_updated_at = ? WHERE user_id = ? AND id = ?",
    ).bind(ctx.now, ctx.now, ctx.userId, id),
    changeStatement(ctx.env, ctx.userId, "workout", id, ctx.now),
  ]);
  await sendToRiderLock(ctx.env, ctx.userId, { kind: "customWorkout", id, deleted: true }, "action");
  return json({ ok: true });
}

/** A .zwo, .erg, .mrc or .fit workout file as the body, `?fileName=` naming it: the draft to open in the builder, not yet saved. */
export async function importWorkoutFile(ctx: Ctx): Promise<Response> {
  const fileName = ctx.url.searchParams.get("fileName") ?? "";
  if (fileName.length === 0 || fileName.length > 200) throw new HttpError("bad_request");
  const bytes = new Uint8Array(await ctx.request.arrayBuffer());
  if (bytes.byteLength === 0) throw new HttpError("bad_request");
  if (bytes.byteLength > MAX_IMPORT_BYTES) throw new HttpError("too_large");
  const rider = await loadRider(ctx.env, ctx.userId, ctx.now);
  try {
    const imported = importWorkout(bytes, fileName, importContextFor(rider.state.profile, derive(rider).ftp));
    const workout = importedCustomWorkout(imported, `custom-${crypto.randomUUID()}`, nowInstant(ctx.now));
    return json({ format: imported.format, notes: imported.notes, adjustedOpenSteps: imported.adjustedOpenSteps, workout, preview: previewWorkout(workout) ?? null } satisfies WorkoutImportView);
  } catch (err) {
    if (err instanceof WorkoutImportError) return refused(err.message);
    throw err;
  }
}

/** Load, IF, zones and steps of a draft in the builder, written as notation from its blocks when it sends those. */
export async function previewDraft(ctx: Ctx): Promise<Response> {
  const body = WorkoutPreviewRequest.safeParse(await readJson(ctx.request));
  if (!body.success) throw new HttpError("bad_request");
  const notation = body.data.notation ?? blocksNotation(body.data.blocks as WorkoutBlock[]);
  const draft: CustomWorkout = { id: "custom-draft", name: body.data.name, notation, notes: "", updatedAt: nowInstant(ctx.now) };
  const preview = previewWorkout(draft, body.data.variant);
  return preview ? json(preview) : refused("The workout has no steps the player can ride.");
}

/** What swapping a workout in for a planned session would do to the day and the week, before the rider commits. */
export async function previewSwap(ctx: Ctx): Promise<Response> {
  const body = SwapPreviewRequest.safeParse(await readJson(ctx.request));
  if (!body.success) throw new HttpError("bad_request");
  const rider = await loadRider(ctx.env, ctx.userId, ctx.now);
  const week = rider.state.plan.weeks.find((w) => w.sessions.some((s) => s.id === body.data.sessionId));
  const session = week?.sessions.find((s) => s.id === body.data.sessionId);
  const template = rider.ctx.lib.template(body.data.workoutId);
  if (!week || !session || !template) throw new HttpError("not_found");
  const preview = customSwapPreview(rider.ctx, template, session, week, rider.state.profile);
  return json({ ...preview, warnings: preview.warnings.map(swapWarningMessage) });
}
