import { PlanOpRequest } from "@zephyr/api";
import type { Env } from "./env";
import { errorResponse, HttpError, json } from "./http";
import { applyPlanOp } from "./planning/ops";

/**
 * One per rider: everything that writes the plan (ops from any client, webhooks, the morning roll) runs here
 * one at a time, so two clients never replan from the same revision at once. The data stays in D1.
 */
export class RiderLock implements DurableObject {
  private tail: Promise<unknown> = Promise.resolve();

  constructor(
    _state: DurableObjectState,
    private readonly env: Env,
  ) {}

  /** Runs `work` after everything queued before it, whether that succeeded or not. */
  run<T>(work: () => Promise<T>): Promise<T> {
    const next = this.tail.then(work, work);
    this.tail = next.catch(() => undefined);
    return next;
  }

  async fetch(request: Request): Promise<Response> {
    const userId = request.headers.get("x-zephyr-user");
    if (!userId) return errorResponse(new HttpError("bad_request"));
    try {
      const body = PlanOpRequest.safeParse(await request.json());
      if (!body.success) throw new HttpError("bad_request");
      const result = await this.run(() => applyPlanOp(this.env, userId, body.data, Date.now()));
      return json(result);
    } catch (err) {
      return errorResponse(err instanceof HttpError ? err : new HttpError("internal"));
    }
  }
}

/** Sends a plan op to the rider's lock. */
export function sendToRiderLock(env: Env, userId: string, body: unknown): Promise<Response> {
  const stub = env.RIDER_LOCK.get(env.RIDER_LOCK.idFromName(userId));
  return stub.fetch("https://rider-lock/ops", {
    method: "POST",
    headers: { "content-type": "application/json", "x-zephyr-user": userId },
    body: JSON.stringify(body),
  });
}
