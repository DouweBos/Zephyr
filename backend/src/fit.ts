import type { FitUploadAnswer } from "@zephyr/api";
import type { Ctx } from "./context";
import { HttpError, json } from "./http";
import type { ReplanAnswer } from "./planning/actions";
import { readRide } from "./planning/fitRide";
import { forwardRide } from "./providers/routes";
import { sendToRiderLock } from "./riderLock";

export const MAX_FIT_BYTES = 25 * 1024 * 1024;
const ID_PATTERN = /^[A-Za-z0-9._-]{1,128}$/;

function fitKey(userId: string, activityId: string): string {
  if (!ID_PATTERN.test(activityId) || activityId.startsWith(".")) throw new HttpError("bad_request");
  return `users/${userId}/fit/${activityId}.fit`;
}

/**
 * Files a ride's FIT in R2 beside its record and recomputes the ride's numbers from it under the rider's lock, replanning
 * (spec/composites/backend.md). A file that isn't a readable FIT is still kept, and answered as such.
 */
export async function putFit(ctx: Ctx): Promise<Response> {
  const activityId = decodeURIComponent(ctx.params[0]);
  const key = fitKey(ctx.userId, activityId);
  const declared = Number(ctx.request.headers.get("content-length") ?? "0");
  if (declared > MAX_FIT_BYTES) throw new HttpError("too_large");
  const body = await ctx.request.arrayBuffer();
  if (body.byteLength > MAX_FIT_BYTES) throw new HttpError("too_large");
  if (body.byteLength === 0) throw new HttpError("bad_request");
  await ctx.env.FIT.put(key, body, { httpMetadata: { contentType: "application/vnd.ant.fit" } });
  // Links the file to the ride in the history, whichever of the two arrives first.
  const linked = await ctx.env.DB.prepare(
    `INSERT INTO activities (user_id, id, fit_key, updated_at) VALUES (?, ?, ?, ?)
     ON CONFLICT(user_id, id) DO UPDATE SET fit_key = excluded.fit_key
     RETURNING summary IS NOT NULL AND deleted = 0 AS recorded`,
  )
    .bind(ctx.userId, activityId, key, ctx.now)
    .first<{ recorded: number | null }>();
  const ride = readRide(new Uint8Array(body));
  let answer: Partial<ReplanAnswer> = {};
  let fit: FitUploadAnswer["fit"] = typeof ride === "string" ? ride : "waiting";
  if (typeof ride !== "string" && linked?.recorded) {
    const res = await sendToRiderLock(ctx.env, ctx.userId, { kind: "fit", id: activityId }, "action");
    if (!res.ok) return res;
    answer = (await res.json()) as ReplanAnswer;
    if (answer.activity) fit = "scored";
  }
  const uploads = await forwardRide(ctx, activityId, body);
  return json({ ...answer, key, uploads, fit } satisfies FitUploadAnswer);
}

export async function getFit(ctx: Ctx): Promise<Response> {
  const key = fitKey(ctx.userId, decodeURIComponent(ctx.params[0]));
  const obj = await ctx.env.FIT.get(key);
  if (!obj) throw new HttpError("not_found");
  return new Response(obj.body, {
    headers: { "content-type": "application/vnd.ant.fit", "cache-control": "private, no-store" },
  });
}
