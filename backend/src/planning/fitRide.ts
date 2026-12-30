// A ride's FIT as the source of its numbers (spec/composites/backend.md): the streams, laps and figures come from the
// file, and the device's own figures are discarded. The verdicts (compliance, the session's load, route and segments)
// are judged afterwards from these streams (engine/src/ride/judge.ts); what only the device knows (the session and
// workout it rode, its route and start, its RPE) stays as a claim the judging checks.
import { type Activity, FITDecodeFailure, type FITRide, readFITRide } from "@zephyr/engine";
import type { Env } from "../env";

/** Figures a device computes for itself, recomputed from the FIT (or left out when the file can't give them). */
const DEVICE_FIGURES = [
  "durationSec", "movingSec", "distanceM", "elevationM", "avgPower", "normalizedPower", "avgHeartRate", "maxHeartRate",
  "avgCadence", "kilojoules", "meanMax", "tss", "streams", "laps",
] as const;

/** The FIT's ride, or why there is none. */
export function readRide(bytes: Uint8Array): FITRide | "unreadable" | "noRide" {
  try {
    return readFITRide(bytes) ?? "noRide";
  } catch (err) {
    if (err instanceof FITDecodeFailure) return "unreadable";
    throw err;
  }
}

export function withFITRide(activity: Activity, ride: FITRide): Activity {
  const out = { ...activity } as Record<string, unknown>;
  for (const key of DEVICE_FIGURES) delete out[key];
  const { sport: _, ...figures } = ride;
  const streams = { ...ride.streams };
  // A virtual ride's FIT has no positions; the device's track still draws its map when it lines up with the file.
  const latlng = activity.streams?.latlng;
  if (!streams.latlng && latlng?.length === streams.time.length) streams.latlng = latlng;
  if (streams.latlng) delete out.track;
  return { ...(out as unknown as Activity), ...figures, streams };
}

/** The activity rebuilt from the FIT filed under its id, or as it came when there's no readable file. */
export async function withStoredFIT(env: Env, userId: string, activity: Activity): Promise<Activity> {
  const row = await env.DB.prepare("SELECT fit_key FROM activities WHERE user_id = ? AND id = ?")
    .bind(userId, activity.id)
    .first<{ fit_key: string | null }>();
  if (!row?.fit_key) return activity;
  const object = await env.FIT.get(row.fit_key);
  if (!object) return activity;
  const ride = readRide(new Uint8Array(await object.arrayBuffer()));
  return typeof ride === "string" ? activity : withFITRide(activity, ride);
}
