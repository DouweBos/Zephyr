// The ride summary's report: computed for a finished ride before it's saved, so nothing is written (spec/engine/training-summary.md).
import { ActivityUpload, type RideReportAnswer } from "@zephyr/api";
import { type Activity, rideReport } from "@zephyr/engine";
import type { Ctx } from "../context";
import { HttpError, json, readJson } from "../http";
import { derive, loadRider } from "./state";

const MAX_RIDE_BYTES = 8 * 1024 * 1024;

export async function postRideReport(ctx: Ctx): Promise<Response> {
  const parsed = ActivityUpload.safeParse(await readJson(ctx.request, MAX_RIDE_BYTES));
  if (!parsed.success) throw new HttpError("bad_request");
  const rider = await loadRider(ctx.env, ctx.userId, ctx.now);
  const ride = parsed.data.activity as unknown as Activity;
  const report = rideReport(rider.ctx, rider.state.plan, rider.activities, { ...ride, laps: ride.laps ?? [] }, derive(rider).fatigueDays);
  return json(report satisfies RideReportAnswer);
}
