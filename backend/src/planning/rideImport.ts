// Import a ride file on any client: a .fit, .gpx or .tcx file read into the history under the rider's lock, the replan,
// and the file forwarded to each connected provider that takes rides, as a recorded ride is.
import type { RideImportAnswer } from "@zephyr/api";
import type { Activity } from "@zephyr/engine";
import type { Ctx } from "../context";
import { HttpError, json } from "../http";
import { readRideFile, RideFileError, rideFormat } from "../rideFiles";
import { forwardRideFile } from "../providers/routes";
import { sendToRiderLock } from "../riderLock";
import type { ReplanAnswer } from "./actions";

const MAX_RIDE_FILE_BYTES = 25 * 1024 * 1024;

/** `POST /api/activities/import?fileName=`: the file as the body. The same file again replaces its ride, never adds a second. */
export async function importRideFile(ctx: Ctx): Promise<Response> {
  const fileName = ctx.url.searchParams.get("fileName") ?? "";
  if (fileName.length === 0 || fileName.length > 200) throw new HttpError("bad_request");
  const format = rideFormat(fileName);
  if (!format) return json({ error: "bad_request", reason: "Zephyr imports rides from .fit, .gpx and .tcx files." }, 400);
  const declared = Number(ctx.request.headers.get("content-length") ?? "0");
  if (declared > MAX_RIDE_FILE_BYTES) throw new HttpError("too_large");
  const bytes = new Uint8Array(await ctx.request.arrayBuffer());
  if (bytes.byteLength === 0) throw new HttpError("bad_request");
  if (bytes.byteLength > MAX_RIDE_FILE_BYTES) throw new HttpError("too_large");
  let read;
  try {
    read = readRideFile(bytes, format);
  } catch (err) {
    if (err instanceof RideFileError) return json({ error: "bad_request", reason: err.message }, 400);
    throw err;
  }
  const { ride, name } = read;
  const startS = Math.floor(Date.parse(ride.startDate) / 1000);
  const activity: Activity = {
    ...ride,
    id: `manual-${startS}`,
    source: "manual",
    name: name || fileName.replace(/\.[^.]+$/, "") || "Ride",
  };
  const res = await sendToRiderLock(ctx.env, ctx.userId, { kind: "import", activities: [activity] }, "action");
  if (!res.ok) return res;
  const answer = (await res.json()) as ReplanAnswer;
  // A FIT is kept like a recorded ride's, so a later backfill sends it too.
  if (format === "fit") {
    const key = `users/${ctx.userId}/fit/${activity.id}.fit`;
    await ctx.env.FIT.put(key, bytes, { httpMetadata: { contentType: "application/vnd.ant.fit" } });
    await ctx.env.DB.prepare("UPDATE activities SET fit_key = ? WHERE user_id = ? AND id = ?").bind(key, ctx.userId, activity.id).run();
  }
  const uploads = await forwardRideFile(ctx, activity.id, bytes.slice().buffer, format);
  return json({ ...answer, format, uploads } satisfies RideImportAnswer);
}
