import type { Plan, PlanOp, PlanOpRequest, PlanOpResult } from "@zephyr/api";
import {
  acceptAddedLoad,
  addedLoad,
  applyTrainingBias,
  assessRiderProfile,
  currentWeek,
  DIMENSION_INFO,
  endPlanBreak,
  evaluateSession,
  moveSession,
  type NudgeFocus,
  PlanEditError,
  type PlanDayChange,
  refreshPlan,
  restoreWeeks,
  revertSessionSwap,
  scheduleWorkout,
  sessionName,
  setSessionVariant,
  setTrainsLimiter,
  shuffleSession,
  skipSession,
  startPlanBreak,
  swapForWorkout,
  swapOptionId,
  swapOptions,
  swapSession,
  swapWarningMessage,
  type TrainingBias,
  type TrainingState,
  type TrainingWeek,
  updatePlan,
  updateProfile,
  weatherSwapReason,
  weekContaining,
} from "@zephyr/engine";
import type { Env } from "../env";
import { HttpError } from "../http";
import {
  changedSessions,
  DERIVED_FIELDS,
  type Derived,
  derive,
  loadRider,
  PROFILE_KEYS,
  profileWrites,
  replanInputs,
  revisionWrites,
  type Rider,
} from "./state";
import { latestRevision, planState, sessionsBetween, weeksBetween } from "./store";
import { forecastFor } from "./weather";

/** A refusal the rider sees as a toast, as the apps' plan commands give it. */
export class Refusal extends Error {}

function weekOf(state: TrainingState, sessionId: string) {
  const week = state.plan.weeks.find((w) => w.sessions.some((s) => s.id === sessionId));
  const session = week?.sessions.find((s) => s.id === sessionId);
  if (!week || !session) throw new Refusal("That session isn't in your plan any more.");
  return { week, session };
}

/** An op's new state and what the apps say about it. */
export interface OpOutcome {
  state: TrainingState;
  messages?: string[];
  warnings?: string[];
  sessionId?: string;
  workoutId?: string;
  days?: PlanDayChange[];
  heldBack?: string[];
}

/** The rider profile's limiter as a nudge focus, as "Train my limiter" follows it. */
export function limiterFocus(rider: Rider, d: Derived): NudgeFocus | undefined {
  const { ctx, state, activities } = rider;
  const p = state.profile;
  const handSet = p.ftpOverride && p.ftpSetAt ? { watts: p.ftpOverride, date: p.ftpSetAt } : undefined;
  const known = p.ftpOverride ?? (d.eFTP > 0 ? d.eFTP : undefined);
  const limiter = assessRiderProfile(activities, p.weightKg, known, ctx.now, p.sex, handSet).limiter;
  return limiter ? DIMENSION_INFO[limiter].focus : undefined;
}

/** One op on the rider's state, as AppSession's plan commands ran it on the device. */
async function run(env: Env, rider: Rider, op: PlanOp): Promise<OpOutcome> {
  const { ctx, state } = rider;
  const d = derive(rider);
  const inputs = replanInputs(rider, d);
  switch (op.kind) {
    case "move": {
      const { week } = weekOf(state, op.sessionId);
      const next = moveSession(ctx, op.sessionId, ctx.cal.dayStart(op.to), week, state.profile, ctx.now, "Moved by you");
      return { state: { ...state, plan: updatePlan(ctx, state.plan, next) }, sessionId: op.sessionId };
    }
    case "skip": {
      const { week } = weekOf(state, op.sessionId);
      return { state: { ...state, plan: updatePlan(ctx, state.plan, skipSession(ctx, op.sessionId, week, "")) }, sessionId: op.sessionId };
    }
    case "swap": {
      const { week, session } = weekOf(state, op.sessionId);
      const forecast = op.option.startsWith("move-") ? await forecastFor(env, rider.area) : [];
      const options = swapOptions(ctx, session, week, state.profile, forecast, ctx.now);
      const option = options.find((o) => swapOptionId(ctx, o) === op.option);
      if (!option) throw new Refusal("That swap isn't on offer any more.");
      const verdict = evaluateSession(ctx, session, forecast, state.profile.weather);
      const reason = verdict.issues.length > 0 ? weatherSwapReason(verdict) : op.reason ?? "Asked to ride indoors";
      return { state: swapSession(ctx, state, option, op.sessionId, reason), sessionId: op.sessionId };
    }
    case "undoSwap":
      weekOf(state, op.sessionId);
      return { state: revertSessionSwap(ctx, state, op.sessionId), sessionId: op.sessionId };
    case "anotherLikeThis": {
      weekOf(state, op.sessionId);
      const shuffled = shuffleSession(ctx, state, op.sessionId);
      if (!shuffled.next) throw new Refusal("Nothing similar fits that day.");
      return { state: shuffled.state, sessionId: op.sessionId, workoutId: shuffled.next.id };
    }
    case "ease":
    case "moveForReadiness": {
      // "Ease the next days" and readiness's move are the tired replan, which moves today's quality session.
      const { state: next, changes } = refreshPlan(ctx, state, inputs, true);
      return { state: next, messages: changes.map((c) => c.message) };
    }
    case "makeLonger": {
      const week = currentWeek(ctx, state.plan);
      const added = week ? addedLoad(ctx, week, ctx.now, d.feeling, d.readiness?.level, state.profile) : undefined;
      if (!added || added.session.id !== op.sessionId) throw new Refusal("Today's ride can't get longer.");
      return { state: acceptAddedLoad(ctx, state, added), sessionId: op.sessionId };
    }
    case "break": {
      const { state: next, changes } = startPlanBreak(ctx, state, op.reason, inputs);
      return { state: next, messages: changes.map((c) => c.message) };
    }
    case "endBreak": {
      const { state: next, changes } = endPlanBreak(ctx, state, inputs);
      return { state: next, messages: changes.map((c) => c.message) };
    }
    case "shape": {
      const shaped = applyTrainingBias(ctx, state, (op.bias ?? undefined) as TrainingBias | undefined, inputs.fitness);
      return { state: shaped.state, heldBack: shaped.notes, days: shaped.days };
    }
    case "replanFromRides": {
      const { state: next, changes } = refreshPlan(ctx, state, inputs);
      return { state: next, messages: changes.map((c) => c.message) };
    }
    case "swapWorkout": {
      const { session } = weekOf(state, op.sessionId);
      const template = ctx.lib.template(op.workoutId);
      if (!template) throw new PlanEditError({ kind: "unknownWorkout" });
      if (session.status !== "planned") throw new PlanEditError({ kind: "notPlanned", name: sessionName(ctx, session) });
      const swapped = swapForWorkout(ctx, state, op.sessionId, template);
      return { state: swapped.state, warnings: swapped.warnings.map(swapWarningMessage), sessionId: op.sessionId, workoutId: template.id };
    }
    case "schedule": {
      const template = ctx.lib.template(op.workoutId);
      if (!template) throw new PlanEditError({ kind: "unknownWorkout" });
      const day = ctx.cal.dayStart(op.day);
      const week = weekContaining(ctx, state.plan, day);
      if (!week) throw new PlanEditError({ kind: "notThisWeek" });
      const result = scheduleWorkout(ctx, template, day, week, state.profile, ctx.now);
      return {
        state: { ...state, plan: updatePlan(ctx, state.plan, result.week) },
        warnings: result.warnings.map(swapWarningMessage),
        sessionId: result.sessionID,
        workoutId: template.id,
      };
    }
    case "setVariant": {
      weekOf(state, op.sessionId);
      return { state: setSessionVariant(ctx, state, op.sessionId, op.variant), sessionId: op.sessionId };
    }
    case "restore": {
      const weeks = op.weeks as unknown as TrainingWeek[];
      if (weeks.some((w) => typeof w.start !== "string" || !Array.isArray(w.sessions))) throw new HttpError("bad_request");
      return { state: restoreWeeks(ctx, state, weeks) };
    }
    case "settings": {
      const fields = Object.entries(op.fields);
      if (fields.some(([k]) => !PROFILE_KEYS.has(k) || DERIVED_FIELDS.has(k))) throw new HttpError("bad_request");
      const next = updateProfile(ctx, state, (p) => {
        const out = p as unknown as Record<string, unknown>;
        for (const [k, v] of fields) {
          if (v === null) delete out[k];
          else out[k] = v;
        }
        return p;
      }, inputs.fitness);
      return { state: next };
    }
    case "limiter": {
      const focus = op.on ? limiterFocus(rider, d) : undefined;
      return { state: setTrainsLimiter(ctx, state, op.on, focus, inputs.fitness) };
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

export async function planAt(env: Env, userId: string): Promise<Plan> {
  const [latest, plan, weeks, sessions] = await Promise.all([
    latestRevision(env, userId),
    planState(env, userId),
    weeksBetween(env, userId, "0000-01-01", "9999-12-31"),
    sessionsBetween(env, userId, "0000-01-01", "9999-12-31"),
  ]);
  return { ...latest, plan, weeks, sessions };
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
      const outcome = await run(env, rider, req.op);
      const { changed } = await commit(env, rider, outcome.state, `op:${req.op.kind}`, nowMs);
      result = {
        applied: true,
        plan: await planAt(env, userId),
        changed,
        messages: outcome.messages ?? [],
        warnings: outcome.warnings ?? [],
        ...(outcome.sessionId ? { sessionId: outcome.sessionId } : {}),
        ...(outcome.workoutId ? { workoutId: outcome.workoutId } : {}),
        ...(outcome.days ? { days: outcome.days } : {}),
        ...(outcome.heldBack ? { heldBack: outcome.heldBack } : {}),
      };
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
