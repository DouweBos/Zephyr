// How the apps drive the planner (TrainingStore and AppSession's plan commands), as pure steps over the rider's profile
// and plan, so the backend runs each plan operation the way the apps do today.
import type { EngineContext } from "../core/context";
import type { Activity, AthleteProfile, BreakReason, NudgeFocus, PlannedSession, RideVariant, TrainingBias, TrainingPlan, TrainingWeek, WorkoutTemplate } from "../core/models";
import { durationMinutes, tss } from "../library/workout";
import { applySwap, revertSwap, type SwapOption } from "../weather/swaps";
import type { WeatherVerdict } from "../weather/forecast";
import { weatherIssueTitle } from "../weather/forecast";
import { biasIsNeutral, blockEnd } from "./bias";
import { endBreak, startBreak } from "./breaks";
import { applyCustomSwap, customSwapPreview, type SwapWarning } from "./customSwap";
import { planDayChanges, type PlanDayChange } from "./dayChanges";
import { extendPlan, regenerateCurrentWeek } from "./generator";
import { clone, isRideKind, rideKind, sessionsOn, templateIdOf, updatePlan, variantOf, weekContaining } from "./plan";
import { endLimiterIfBlockOver } from "./profile";
import { applyAddedLoad, type AddedLoad } from "./readinessAdvice";
import { replan, type ReplanChange } from "./replanner";
import { checkIn, type Feeling, type ReadinessLevel } from "../metrics/readiness";
import { nextAlternative } from "./suggester";

/** What the planner keeps per rider: TrainingStore's profile, plan and onboarded flag. */
export interface TrainingState {
  profile: AthleteProfile;
  plan: TrainingPlan;
  onboarded: boolean;
}

/** What a replan reads besides the state: the rider's rides, today's fitness (CTL) and readiness. */
export interface ReplanInputs {
  activities: readonly Activity[];
  fitness: number;
  readiness?: ReadinessLevel;
}

export const currentWeek = (ctx: EngineContext, plan: TrainingPlan): TrainingWeek | undefined => weekContaining(ctx, plan, ctx.now);

const touched = (ctx: EngineContext, profile: AthleteProfile): AthleteProfile => ({ ...profile, updatedAt: ctx.now });

/** Onboarding's first plan: from scratch, anchored on this week. */
export function completeOnboarding(ctx: EngineContext, profile: AthleteProfile, fitness: number): TrainingState {
  const p: AthleteProfile = { ...touched(ctx, profile), ...(profile.ftpOverride !== undefined ? { ftpSetAt: ctx.now } : {}) };
  return { profile: p, onboarded: true, plan: extendPlan(ctx, undefined, profile, fitness, ctx.now) };
}

/** A settings change re-plans the rest of this week and everything after it. */
export function updateProfile(
  ctx: EngineContext,
  state: TrainingState,
  change: (profile: AthleteProfile) => AthleteProfile,
  fitness: number,
): TrainingState {
  let profile = touched(ctx, change(clone(state.profile)));
  // The rider profile reads a hand-set FTP only when it's newer than the 20-minute best.
  if (profile.ftpOverride !== state.profile.ftpOverride) {
    const { ftpSetAt: _, ...rest } = profile;
    profile = profile.ftpOverride === undefined ? rest : { ...rest, ftpSetAt: ctx.now };
  }
  if (!state.onboarded) return { ...state, profile };
  const strengthChanged = profile.strengthPerWeek !== state.profile.strengthPerWeek;
  return { ...state, profile, plan: regenerateCurrentWeek(ctx, state.plan, profile, fitness, ctx.now, strengthChanged) };
}

/** Extends the plan ahead and reconciles this week with what was ridden; `tired` is "ease the next days". */
export function refreshPlan(
  ctx: EngineContext,
  state: TrainingState,
  inputs: ReplanInputs,
  tired = false,
): { state: TrainingState; changes: ReplanChange[] } {
  const ended = endLimiterIfBlockOver(state.profile, ctx.now);
  const profile = ended.ended ? touched(ctx, ended.profile) : state.profile;
  let plan = extendPlan(ctx, state.plan, profile, inputs.fitness, ctx.now);
  let changes: ReplanChange[] = [];
  const week = currentWeek(ctx, plan);
  if (week) {
    const r = replan(ctx, week, inputs.activities, ctx.now, profile, { tired, readiness: inputs.readiness });
    if (JSON.stringify(r.week) !== JSON.stringify(week)) plan = updatePlan(ctx, plan, r.week);
    changes = r.changes;
  }
  return { state: { ...state, profile, plan }, changes };
}

/** The morning check-in; a tired day re-plans only when this week holds a harder-nudged session to pause. */
export function recordCheckIn(
  ctx: EngineContext,
  state: TrainingState,
  feeling: Feeling,
  inputs: ReplanInputs,
): { state: TrainingState; changes: ReplanChange[] } {
  const next = { ...state, profile: touched(ctx, checkIn(ctx, state.profile, feeling, ctx.now)) };
  const harder = currentWeek(ctx, next.plan)?.sessions.some((s) => s.nudgedHarder === true) ?? false;
  return feeling <= 2 && harder ? refreshPlan(ctx, next, inputs) : { state: next, changes: [] };
}

/** "Shape my training": nudges from today on (undefined or neutral clears them), with the days they rewrote. */
export function applyTrainingBias(
  ctx: EngineContext,
  state: TrainingState,
  bias: TrainingBias | undefined,
  fitness: number,
): { state: TrainingState; days: PlanDayChange[]; notes: string[] } {
  const next = updateProfile(
    ctx,
    state,
    (p) => {
      const { trainingBias: _, ...rest } = p;
      return bias && !biasIsNeutral(bias) ? { ...rest, trainingBias: bias } : rest;
    },
    fitness,
  );
  return { state: next, days: planDayChanges(ctx, state.plan, next.plan, ctx.now), notes: nudgeNotesAhead(ctx, next.plan) };
}

/** Where a safety rule limited the nudges in this week or the ones ahead, each said once. */
export function nudgeNotesAhead(ctx: EngineContext, plan: TrainingPlan): string[] {
  const start = ctx.cal.startOfWeek(ctx.now);
  return [...new Set(plan.weeks.filter((w) => w.start >= start).flatMap((w) => w.nudgeNotes ?? []))];
}

/** Checking in sick, injured or travelling pauses the plan from today. */
export function startPlanBreak(ctx: EngineContext, state: TrainingState, reason: BreakReason, inputs: ReplanInputs) {
  return refreshPlan(ctx, updateProfile(ctx, state, (p) => startBreak(ctx, p, reason, ctx.now), inputs.fitness), inputs);
}

/** Back from a break: the rest of this week and the weeks after re-plan with the return ramp. */
export function endPlanBreak(ctx: EngineContext, state: TrainingState, inputs: ReplanInputs) {
  return refreshPlan(ctx, updateProfile(ctx, state, (p) => endBreak(ctx, p, ctx.now), inputs.fitness), inputs);
}

/** "Train my limiter" on for the rest of this block (`focus` is the rider profile's limiter), or off. */
export function setTrainsLimiter(ctx: EngineContext, state: TrainingState, on: boolean, focus: NudgeFocus | undefined, fitness: number) {
  const until = blockEnd(ctx, state.plan.anchor, ctx.now);
  return updateProfile(
    ctx,
    state,
    (p) => {
      const { trainsLimiter: _t, limiterFocus: _f, limiterUntil: _u, limiterEnded: _e, ...rest } = p;
      return on ? { ...rest, trainsLimiter: true, ...(focus ? { limiterFocus: focus } : {}), limiterUntil: until } : rest;
    },
    fitness,
  );
}

/** A changed week back into the plan. */
const withWeek = (ctx: EngineContext, state: TrainingState, week: TrainingWeek): TrainingState => ({
  ...state,
  plan: updatePlan(ctx, state.plan, week),
});

function weekOf(ctx: EngineContext, plan: TrainingPlan, sessionID: string): TrainingWeek | undefined {
  return plan.weeks.find((w) => w.sessions.some((s) => s.id === sessionID));
}

/** The weather card's reason: the worst issue's title. */
export const weatherSwapReason = (verdict: WeatherVerdict): string =>
  verdict.issues[0] ? weatherIssueTitle(verdict.issues[0]) : "weather";

/** A weather swap (or "ride indoors", reason "Asked to ride indoors"). */
export function swapSession(ctx: EngineContext, state: TrainingState, option: SwapOption, sessionID: string, reason: string): TrainingState {
  const week = weekOf(ctx, state.plan, sessionID);
  return week ? withWeek(ctx, state, applySwap(ctx, option, sessionID, week, reason, state.profile)) : state;
}

/** Undoes any swap the session took part in: weather, a move or a custom workout. */
export function revertSessionSwap(ctx: EngineContext, state: TrainingState, sessionID: string): TrainingState {
  const week = weekOf(ctx, state.plan, sessionID);
  return week ? withWeek(ctx, state, revertSwap(ctx, sessionID, week)) : state;
}

/** "Another like this": the next similar workout, aimed at the day's slot as the planner did. */
export function shuffleSession(
  ctx: EngineContext,
  state: TrainingState,
  sessionID: string,
): { state: TrainingState; next?: WorkoutTemplate } {
  const week = weekOf(ctx, state.plan, sessionID);
  const session = week?.sessions.find((s) => s.id === sessionID);
  const template = session && isRideKind(session.kind) ? ctx.lib.template(templateIdOf(session.kind)) : undefined;
  if (!week || !session || session.status !== "planned" || !template) return { state };
  const variant = variantOf(session.kind) ?? "outdoor";
  const others = sessionsOn(ctx, week, session.date)
    .filter((s) => s.id !== session.id)
    .reduce((a, s) => a + s.durationMinutes, 0);
  const slot = (state.profile.availability[String(ctx.cal.weekday(session.date))] ?? 0) - others;
  const aim = state.profile.focus === "climbing" || state.profile.focus === "endurance" ? 95 : 80;
  const minutes = session.isKey ? Math.max(Math.min(slot, aim), 30) : session.durationMinutes;
  const next = nextAlternative(ctx, template, minutes, variant);
  if (!next) return { state };
  return { state: withWeek(ctx, state, resessioned(week, sessionID, next, variant)), next };
}

function resessioned(week: TrainingWeek, sessionID: string, template: WorkoutTemplate, variant: RideVariant): TrainingWeek {
  const next = clone(week);
  const s = next.sessions.find((x) => x.id === sessionID)!;
  s.kind = rideKind(template.id, variant);
  s.durationMinutes = durationMinutes(template, variant);
  s.plannedTSS = tss(template, variant);
  return next;
}

/** Indoors or outdoors for a planned ride: its length and load follow the variant. */
export function setSessionVariant(ctx: EngineContext, state: TrainingState, sessionID: string, variant: RideVariant): TrainingState {
  const week = weekOf(ctx, state.plan, sessionID);
  const session = week?.sessions.find((s) => s.id === sessionID);
  const template = session ? ctx.lib.template(templateIdOf(session.kind)) : undefined;
  return week && template ? withWeek(ctx, state, resessioned(week, sessionID, template, variant)) : state;
}

/** Readiness's "a longer easy ride today", accepted. */
export function acceptAddedLoad(ctx: EngineContext, state: TrainingState, added: AddedLoad): TrainingState {
  const week = currentWeek(ctx, state.plan);
  return week ? withWeek(ctx, state, applyAddedLoad(added, week)) : state;
}

/** Swaps a workout (custom or library) in for a planned session, with the warnings the preview gave. */
export function swapForWorkout(
  ctx: EngineContext,
  state: TrainingState,
  sessionID: string,
  template: WorkoutTemplate,
): { state: TrainingState; warnings: SwapWarning[] } {
  const week = weekOf(ctx, state.plan, sessionID);
  const session: PlannedSession | undefined = week?.sessions.find((s) => s.id === sessionID);
  if (!week || !session || session.status !== "planned") return { state, warnings: [] };
  const warnings = customSwapPreview(ctx, template, session, week, state.profile).warnings;
  return { state: withWeek(ctx, state, applyCustomSwap(ctx, template, sessionID, week, state.profile)), warnings };
}

/** Undo for a plan command: every week the change touched, as it was. */
export function changedWeeks(before: TrainingPlan, after: TrainingPlan): TrainingWeek[] {
  return before.weeks.filter((old) => {
    const now = after.weeks.find((w) => w.start === old.start);
    return JSON.stringify(now) !== JSON.stringify(old);
  });
}

/** Puts weeks back, as the restore command does. */
export function restoreWeeks(ctx: EngineContext, state: TrainingState, weeks: readonly TrainingWeek[]): TrainingState {
  return weeks.reduce((s, w) => withWeek(ctx, s, w), state);
}
