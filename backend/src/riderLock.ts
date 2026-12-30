import { PlanOpRequest } from "@zephyr/api";
import type { Env } from "./env";
import { errorResponse, HttpError, json } from "./http";
import { type LockAction, runAction } from "./planning/actions";
import { applyPlanOp } from "./planning/ops";

/**
 * One per rider: everything that writes the plan (ops from any client, onboarding, check-ins, strength logs, later
 * webhooks and the morning roll) runs here one at a time, so two writes never replan from the same revision at once.
 * The data stays in D1.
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
      const body = await request.json();
      if (new URL(request.url).pathname === "/action") {
        // Routes validate actions before they reach the lock.
        return json(await this.run(() => runAction(this.env, userId, body as LockAction, Date.now())));
      }
      const op = PlanOpRequest.safeParse(body);
      if (!op.success) throw new HttpError("bad_request");
      return json(await this.run(() => applyPlanOp(this.env, userId, op.data, Date.now())));
    } catch (err) {
      if (!(err instanceof HttpError)) console.error("rider lock", err);
      return errorResponse(err instanceof HttpError ? err : new HttpError("internal"));
    }
  }
}

/** Sends a plan op, or another write that replans, to the rider's lock. */
export function sendToRiderLock(env: Env, userId: string, body: PlanOpRequest | LockAction, path: "ops" | "action" = "ops"): Promise<Response> {
  const stub = env.RIDER_LOCK.get(env.RIDER_LOCK.idFromName(userId));
  return stub.fetch(`https://rider-lock/${path}`, {
    method: "POST",
    headers: { "content-type": "application/json", "x-zephyr-user": userId },
    body: JSON.stringify(body),
  });
}
