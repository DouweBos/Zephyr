import type { PlanOp, PlanOpRequest, PlanOpResult } from "@zephyr/api";
import {
  acceptAddedLoad,
  addedLoad,
  applyTrainingBias,
  currentWeek,
  endPlanBreak,
  evaluateSession,
  moveSession,
  PlanEditError,
  refreshPlan,
  revertSessionSwap,
  shuffleSession,
  skipSession,
  startPlanBreak,
  swapForWorkout,
  swapOptionId,
  swapOptions,
  swapSession,
  type TrainingBias,
  type TrainingState,
  updatePlan,
  weatherSwapReason,
} from "@zephyr/engine";
import type { Env } from "../env";
import { HttpError } from "../http";
import { changedSessions, derive, loadRider, profileWrites, replanInputs, revisionWrites, type Rider } from "./state";
import { latestRevision, sessionsBetween, weeksBetween } from "./store";
import { forecastFor } from "./weather";

/** A refusal the rider sees as a toast, as the apps' plan commands give it. */
class Refusal extends Error {}

function weekOf(state: TrainingState, sessionId: string) {
  const week = state.plan.weeks.find((w) => w.sessions.some((s) => s.id === sessionId));
  const session = week?.sessions.find((s) => s.id === sessionId);
  if (!week || !session) throw new Refusal("That session isn't in your plan any more.");
  return { week, session };
}

/** One op on the rider's state, as AppSession's plan commands run it. */
async function run(env: Env, rider: Rider, op: PlanOp): Promise<TrainingState> {
  const { ctx, state } = rider;
  const d = derive(rider);
  const inputs = replanInputs(rider, d);
  switch (op.kind) {
    case "move": {
      const { week } = weekOf(state, op.sessionId);
      const next = moveSession(ctx, op.sessionId, ctx.cal.dayStart(op.to), week, state.profile, ctx.now, "Moved by you");
      return { ...state, plan: updatePlan(ctx, state.plan, next) };
    }
    case "skip": {
      const { week } = weekOf(state, op.sessionId);
      return { ...state, plan: updatePlan(ctx, state.plan, skipSession(ctx, op.sessionId, week, "")) };
    }
    case "swap": {
      const { week, session } = weekOf(state, op.sessionId);
      const forecast = await forecastFor(env, rider.area);
      const options = swapOptions(ctx, session, week, state.profile, forecast, ctx.now);
      const option = options.find((o) => swapOptionId(ctx, o) === op.option);
      if (!option) throw new Refusal("That swap isn't on offer any more.");
      const verdict = evaluateSession(ctx, session, forecast, state.profile.weather);
      const reason = verdict.issues.length > 0 ? weatherSwapReason(verdict) : "Asked to ride indoors";
      return swapSession(ctx, state, option, op.sessionId, reason);
    }
    case "undoSwap":
      weekOf(state, op.sessionId);
      return revertSessionSwap(ctx, state, op.sessionId);
    case "anotherLikeThis": {
      weekOf(state, op.sessionId);
      const shuffled = shuffleSession(ctx, state, op.sessionId);
      if (!shuffled.next) throw new Refusal("There's no other workout like this one for that day.");
      return shuffled.state;
    }
    case "ease":
    case "moveForReadiness":
      // "Ease the next days" and readiness's move are the tired replan, which moves today's quality session.
      return refreshPlan(ctx, state, inputs, true).state;
    case "makeLonger": {
      const week = currentWeek(ctx, state.plan);
      const added = week ? addedLoad(ctx, week, ctx.now, d.feeling, d.readiness?.level, state.profile) : undefined;
      if (!added || added.session.id !== op.sessionId) throw new Refusal("Today's ride can't get longer.");
      return acceptAddedLoad(ctx, state, added);
    }
    case "break":
      return startPlanBreak(ctx, state, op.reason, inputs).state;
    case "endBreak":
      return endPlanBreak(ctx, state, inputs).state;
    case "shape":
      return applyTrainingBias(ctx, state, (op.bias ?? undefined) as TrainingBias | undefined, inputs.fitness).state;
    case "replanFromRides":
      return refreshPlan(ctx, state, inputs).state;
    case "swapForCustom": {
      const { session } = weekOf(state, op.sessionId);
      const template = ctx.lib.template(op.workoutId);
      if (!template) throw new PlanEditError({ kind: "unknownWorkout" });
      if (session.status !== "planned") throw new Refusal("That session isn't planned any more.");
      return swapForWorkout(ctx, state, op.sessionId, template).state;
    }
  }
}

/** Writes what an engine step produced: the profile fields it changed and, when the plan changed, a new revision. */
export async function commit(
  env: Env,
  rider: Rider,
  next: TrainingState,
  reason: string,
  nowMs: number,
  extra: D1PreparedStatement[] = [],
): Promise<{ revision: number; changed: string[] }> {
  const statements = [...extra, ...profileWrites(env, rider.userId, rider.state.profile, next.profile, nowMs)];
  const changed = changedSessions(rider.state.plan, next.plan);
  let revision = rider.revision;
  if (changed.length > 0 || JSON.stringify(rider.state.plan.weeks) !== JSON.stringify(next.plan.weeks)) {
    const written = revisionWrites(env, rider, next.plan, reason, nowMs);
    revision = written.revision;
    statements.push(...written.statements);
  }
  if (statements.length > 0) await env.DB.batch(statements);
  return { revision, changed };
}

export async function planAt(env: Env, userId: string) {
  const latest = await latestRevision(env, userId);
  const [weeks, sessions] = await Promise.all([
    weeksBetween(env, userId, "0000-01-01", "9999-12-31"),
    sessionsBetween(env, userId, "0000-01-01", "9999-12-31"),
  ]);
  return { ...latest, weeks, sessions };
}

/**
 * Applies one op against the latest revision; called only inside the rider's lock. A retried `opId` answers what it
 * answered first; a refusal leaves the plan as it was and gives the planner's reason.
 */
export async function applyPlanOp(env: Env, userId: string, req: PlanOpRequest, nowMs: number): Promise<PlanOpResult> {
  const done = await env.DB.prepare("SELECT result FROM plan_ops WHERE user_id = ? AND op_id = ?")
    .bind(userId, req.opId)
    .first<{ result: string }>();
  if (done) return JSON.parse(done.result) as PlanOpResult;
  const rider = await loadRider(env, userId, nowMs);
  if (req.baseRevision > rider.revision) throw new HttpError("bad_request");
  let result: PlanOpResult;
  if (!rider.state.onboarded) {
    result = { applied: false, reason: "Finish onboarding first: there's no plan to change yet." };
  } else {
    try {
      const next = await run(env, rider, req.op);
      const { changed } = await commit(env, rider, next, `op:${req.op.kind}`, nowMs);
      result = { applied: true, plan: await planAt(env, userId), changed };
    } catch (err) {
      if (!(err instanceof Refusal || err instanceof PlanEditError)) throw err;
      result = { applied: false, reason: err.message };
    }
  }
  await env.DB.prepare("INSERT INTO plan_ops (user_id, op_id, result, created_at) VALUES (?, ?, ?, ?)")
    .bind(userId, req.opId, JSON.stringify(result), nowMs)
    .run();
  return result;
}
