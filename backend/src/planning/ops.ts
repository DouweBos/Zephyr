import type { PlanOpRequest, PlanOpResult } from "@zephyr/api";
import type { Env } from "../env";
import { HttpError } from "../http";
import { latestRevision } from "./store";

/**
 * Applies one op against the latest revision; called only inside the rider's lock. A retried `opId` answers
 * what it answered first. The engine isn't ported yet, so every new op answers 501.
 */
export async function applyPlanOp(env: Env, userId: string, req: PlanOpRequest, _now: number): Promise<PlanOpResult> {
  const done = await env.DB.prepare("SELECT result FROM plan_ops WHERE user_id = ? AND op_id = ?")
    .bind(userId, req.opId)
    .first<{ result: string }>();
  if (done) return JSON.parse(done.result) as PlanOpResult;
  const latest = await latestRevision(env, userId);
  if (req.baseRevision > latest.revision) throw new HttpError("bad_request");
  throw new HttpError("not_implemented");
}
