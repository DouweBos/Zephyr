// A provider's ride reaching the history: stored and replanned in the rider's lock, as a device upload is.
import type { Activity as EngineActivity } from "@zephyr/engine";
import type { Activity } from "../activity";
import type { Env } from "../env";
import { sendToRiderLock } from "../riderLock";

/** Rides from a pull or a webhook into the history; the plan follows and a level or badge reaches the phone. */
export async function ingestRides(env: Env, userId: string, activities: Activity[]): Promise<Response | null> {
  if (activities.length === 0) return null;
  const res = await sendToRiderLock(env, userId, { kind: "import", activities: activities as unknown as EngineActivity[] }, "action");
  if (!res.ok) console.warn(`ingest ${activities.length} rides: ${res.status}`);
  return res;
}

/** A ride the provider deleted leaves the history too. */
export async function forgetRide(env: Env, userId: string, id: string): Promise<void> {
  const res = await sendToRiderLock(env, userId, { kind: "deleteActivity", id }, "action");
  if (!res.ok) console.warn(`forget ride: ${res.status}`);
}
