// Which strength session a week plans (spec/engine/week-planner.md, Strength selection): whole-body sessions by phase,
// equipment, the day's time and novice status, rotating week to week, with no heavy legs the day before the long ride.
import type { EngineContext } from "../core/context";
import type { AthleteProfile, MovementPattern, StrengthSessionTemplate } from "../core/models";
import { isOnRamp } from "../core/models";
import type { Library } from "../library/library";
import { strengthMinutes } from "../library/strength";
import { CYCLE_LENGTH, type CyclePosition, ON_RAMP_CYCLES } from "./periodization";

/** Sessions this short are the time-pressed fallback, not the rotation (convention: Zephyr). */
export const EXPRESS_MINUTES = 25;
/** Lower-body sets at RPE 7 or more that make a session heavy on the legs (convention: Zephyr). */
export const HEAVY_LEG_SETS = 4;
const LOWER_BODY: MovementPattern[] = ["squat", "hinge", "lunge", "stepUp", "plyometric"];

/** Hard lower-body sets: squats, hinges, lunges, step-ups and jumps at RPE 7 or more. */
export function legSets(lib: Library, template: StrengthSessionTemplate): number {
  let sets = 0;
  for (const p of template.exercises) {
    const pattern = lib.exercise(p.exerciseID)?.pattern;
    if (pattern && LOWER_BODY.includes(pattern) && p.rpe >= 7) sets += p.sets;
  }
  return sets;
}

export function isLegHeavy(lib: Library, template: StrengthSessionTemplate): boolean {
  return legSets(lib, template) >= HEAVY_LEG_SETS;
}

const isExpress = (t: StrengthSessionTemplate) => strengthMinutes(t) <= EXPRESS_MINUTES;

/** Sessions written for the rider's equipment when there are at least two, else the ones for any equipment. */
function forEquipment(pool: StrengthSessionTemplate[], profile: AthleteProfile): StrengthSessionTemplate[] {
  const written = pool.filter((s) => s.equipment?.includes(profile.equipment));
  return written.length >= 2 ? written : pool.filter((s) => s.equipment === undefined);
}

/** The week's rotation: novice sessions in the on-ramps' first cycles, whole body in base and build, mobility in recovery. */
export function strengthTemplates(ctx: EngineContext, position: CyclePosition, profile: AthleteProfile): StrengthSessionTemplate[] {
  const all = ctx.lib.strengthSessions;
  const novice = ctx.lib.noviceSessions;
  if (isOnRamp(profile.focus) && position.cycle <= ON_RAMP_CYCLES && position.phase !== "recovery" && novice.length > 0) {
    return novice;
  }
  const wholeBody = (phase: StrengthSessionTemplate["phase"]) =>
    forEquipment(all.filter((s) => s.phase === phase && s.focus === "wholeBody" && !(s.novice ?? false) && !isExpress(s)), profile);
  switch (position.phase) {
    case "base": {
      const power = all.filter((s) => s.phase === "foundation" && s.focus === "power");
      const withPower = profile.focus === "sprint" || (!isOnRamp(profile.focus) && position.cycle % 2 === 0);
      return [...wholeBody("foundation"), ...(withPower ? power : [])];
    }
    case "build":
      return wholeBody("maintenance");
    case "recovery":
      return all.filter((s) => s.phase === "mobility");
  }
}

/** The week's place in the whole plan, so the rotation carries on from one week to the next. */
export function strengthTurn(position: CyclePosition, count: number, k: number): number {
  return ((position.cycle - 1) * CYCLE_LENGTH + position.weekInCycle - 1) * Math.max(count, 1) + k;
}

/**
 * One day's session: the rotation's next one that fits the day's time; the day before the long ride, one light on the
 * legs (an upper-body session when the rotation has none); with too little time, an express session.
 */
export function chooseStrength(
  ctx: EngineContext,
  pool: StrengthSessionTemplate[],
  profile: AthleteProfile,
  turn: number,
  minutes: number,
  dayBeforeLongRide: boolean,
): StrengthSessionTemplate | undefined {
  if (pool.length === 0) return undefined;
  const start = turn % pool.length;
  const ordered = [...pool.slice(start), ...pool.slice(0, start)];
  const fits = (t: StrengthSessionTemplate) => strengthMinutes(t) <= minutes;
  const light = (t: StrengthSessionTemplate) => !isLegHeavy(ctx.lib, t);
  if (dayBeforeLongRide) {
    const upper = forEquipment(
      ctx.lib.strengthSessions.filter((s) => s.focus === "upperBody" && !(s.novice ?? false)),
      profile,
    );
    const lightPick =
      ordered.find((t) => light(t) && fits(t)) ??
      (upper.length > 0 ? [...upper.slice(turn % upper.length), ...upper.slice(0, turn % upper.length)].find(fits) : undefined);
    if (lightPick) return lightPick;
  }
  const pick = ordered.find(fits);
  if (pick) return pick;
  const express = forEquipment(
    ctx.lib.strengthSessions.filter((s) => s.focus === "wholeBody" && !(s.novice ?? false) && isExpress(s)),
    profile,
  ).filter(fits);
  if (express.length > 0) return express[turn % express.length];
  return [...ordered].sort((a, b) => strengthMinutes(a) - strengthMinutes(b))[0];
}
