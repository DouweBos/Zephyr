// Read routes the engine computes on demand: Today, Progress, achievements and the public sample plans.
import { ProgressRange, type ProgressView, type SamplePlansView, type TodayView } from "@zephyr/api";
import {
  type Activity,
  addedExtraMinutes,
  addedLoad,
  addedLoadMessage,
  assessRiderProfile,
  computeProgression,
  currentWeek,
  eftpHistory,
  estimateCriticalPowerFrom,
  fitnessForecast,
  flaggedSessions,
  FORM_STATE_ADVICE,
  FORM_STATE_TITLES,
  formState,
  nextMilestone,
  powerRecords,
  predictFTP,
  predictionTuning,
  READINESS_ADVICE,
  READINESS_HEADLINES,
  readinessMove,
  readinessMoveMessage,
  samplePlan,
  summaryTotals,
  swapOptionId,
  swapOptions,
  timeInZones,
  type TrainingFocus,
  weatherSwapReason,
  weekPlannedMinutes,
  weekPlannedTSS,
  curveSince,
  isRideKind,
  sessionById,
  stepsFor,
  templateIdOf,
} from "@zephyr/engine";
import type { Ctx } from "../context";
import { HttpError, json } from "../http";
import { derive, engineContext, loadRider } from "./state";
import { forecastFor } from "./weather";

const RECENT = 5;
const COMING_UP = 3;
const FOCUSES: TrainingFocus[] = ["gettingStarted", "comeback", "allRound", "climbing", "sprint", "endurance"];

/** An activity without its per-second streams, for lists. */
function brief(a: Activity): Omit<Activity, "streams"> {
  const { streams: _, ...rest } = a;
  return rest;
}

export async function getToday(ctx: Ctx): Promise<Response> {
  const rider = await loadRider(ctx.env, ctx.userId, ctx.now);
  const { ctx: engine, state } = rider;
  const cal = engine.cal;
  const today = cal.startOfDay(engine.now);
  const d = derive(rider);
  const week = currentWeek(engine, state.plan);
  const sessions = state.plan.weeks.flatMap((w) => w.sessions);
  const forecast = state.onboarded ? await forecastFor(ctx.env, rider.area) : [];
  const weather = flaggedSessions(engine, sessions, forecast, state.profile.weather).map(({ session, verdict }) => {
    const home = state.plan.weeks.find((w) => w.sessions.some((s) => s.id === session.id))!;
    const options = swapOptions(engine, session, home, state.profile, forecast, engine.now);
    return {
      sessionId: session.id,
      reason: weatherSwapReason(verdict),
      verdict,
      options: options.map((o) => ({ id: swapOptionId(engine, o), ...o })),
    };
  });
  const move = week ? readinessMove(engine, week, engine.now, d.readiness?.level, state.profile) : undefined;
  const added = week ? addedLoad(engine, week, engine.now, d.feeling, d.readiness?.level, state.profile) : undefined;
  const progression = computeProgression(engine, rider.activities, state.plan, engine.now);
  return json({
    date: cal.day(today),
    onboarded: state.onboarded,
    readiness: d.readiness
      ? { ...d.readiness, headline: READINESS_HEADLINES[d.readiness.level], advice: READINESS_ADVICE[d.readiness.level] }
      : null,
    sessions: sessions.filter((s) => cal.isSameDay(s.date, today)),
    advice: {
      move: move ? { sessionId: move.session.id, day: move.day ? cal.day(move.day) : null, message: readinessMoveMessage(engine, move) } : null,
      addedLoad: added
        ? { sessionId: added.session.id, templateId: added.template.id, extraMinutes: addedExtraMinutes(added), message: addedLoadMessage(added) }
        : null,
    },
    weather,
    block: nextMilestone(engine, state.plan, engine.now) ?? null,
    week: week
      ? { ...week, plannedTSS: weekPlannedTSS(week), plannedMinutes: weekPlannedMinutes(week) }
      : null,
    form: d.today
      ? { ...d.today, state: formState(d.today.form), title: FORM_STATE_TITLES[formState(d.today.form)], advice: FORM_STATE_ADVICE[formState(d.today.form)] }
      : null,
    ftp: d.ftp,
    level: progression.level,
    streak: progression.streak,
    comingUp: sessions.filter((s) => s.date >= cal.addDays(today, 1) && s.status === "planned").slice(0, COMING_UP),
    recent: rider.activities.slice(-RECENT).reverse().map(brief),
  } satisfies TodayView);
}

const RANGE_DAYS: Record<ProgressRange, number | undefined> = { "4w": 28, "12w": 84, "1y": 365, all: undefined };

export async function getProgress(ctx: Ctx): Promise<Response> {
  const range = ProgressRange.safeParse(ctx.url.searchParams.get("range") ?? "12w");
  if (!range.success) throw new HttpError("bad_request");
  const rider = await loadRider(ctx.env, ctx.userId, ctx.now);
  const { ctx: engine, state, activities } = rider;
  const cal = engine.cal;
  const d = derive(rider);
  const days = RANGE_DAYS[range.data];
  const start = days === undefined ? (activities[0]?.startDate ?? engine.now) : cal.addDays(cal.startOfDay(engine.now), -days);
  const inRange = activities.filter((a) => a.startDate >= start);
  const forecast = d.today ? fitnessForecast(engine, d.today, state.plan, undefined, d.fatigueDays) : [];
  const profile = state.profile;
  const handSet = profile.ftpOverride && profile.ftpSetAt ? { watts: profile.ftpOverride, date: profile.ftpSetAt } : undefined;
  const weeks = new Map<string, { start: string; tss: number; plannedTSS: number }>();
  for (const a of inRange) {
    const w = cal.startOfWeek(a.startDate);
    const row = weeks.get(w) ?? { start: cal.day(w), tss: 0, plannedTSS: 0 };
    row.tss += a.tss ?? 0;
    weeks.set(w, row);
  }
  for (const w of state.plan.weeks) {
    if (w.start < cal.startOfWeek(start)) continue;
    const row = weeks.get(w.start) ?? { start: cal.day(w.start), tss: 0, plannedTSS: 0 };
    row.plannedTSS = weekPlannedTSS(w);
    weeks.set(w.start, row);
  }
  return json({
    range: range.data,
    fitness: d.series.filter((p) => p.date >= start),
    forecast,
    powerCurve: curveSince(activities, start),
    riderProfile: assessRiderProfile(activities, profile.weightKg, d.ftp, engine.now, profile.sex, handSet),
    ftp: d.ftp,
    estimate: estimateCriticalPowerFrom(engine, activities),
    prediction:
      predictFTP(engine, d.ftp, eftpHistory(engine, activities, 16, engine.now), d.series, forecast, predictionTuning(profile.ftpPredictions ?? [])) ??
      null,
    weeklyLoad: [...weeks.values()].sort((a, b) => (a.start < b.start ? -1 : 1)),
    totals: summaryTotals(activities, start, engine.now),
    zones: timeInZones(inRange, d.ftp, (a) => {
      const session = a.plannedSessionID ? sessionById(state.plan, a.plannedSessionID) : undefined;
      const template = session && isRideKind(session.kind) ? engine.lib.template(templateIdOf(session.kind)) : undefined;
      return template ? stepsFor(template, "indoor") : undefined;
    }),
    bests: powerRecords(activities, start),
  } satisfies ProgressView);
}

export async function getAchievements(ctx: Ctx): Promise<Response> {
  const rider = await loadRider(ctx.env, ctx.userId, ctx.now);
  const progression = computeProgression(rider.ctx, rider.activities, rider.state.plan, rider.ctx.now);
  await ctx.env.DB.prepare(
    `INSERT INTO progression (user_id, state, updated_at) VALUES (?, ?, ?)
     ON CONFLICT(user_id) DO UPDATE SET state = excluded.state, updated_at = excluded.updated_at`,
  )
    .bind(ctx.userId, JSON.stringify(progression), ctx.now)
    .run();
  return json(progression);
}

/** One cycle per focus for a template rider, at `hours` a week (8 by default), from this week in `tz`. Public. */
export async function getSamplePlans(ctx: Ctx): Promise<Response> {
  const hours = Number(ctx.url.searchParams.get("hours") ?? "8");
  if (!Number.isFinite(hours) || hours < 2 || hours > 25) throw new HttpError("bad_request");
  const engine = engineContext(ctx.url.searchParams.get("tz") ?? "UTC", ctx.now);
  const focus = ctx.url.searchParams.get("focus");
  const focuses = focus ? FOCUSES.filter((f) => f === focus) : FOCUSES;
  if (focuses.length === 0) throw new HttpError("bad_request");
  return json({
    hours,
    plans: focuses.map((f) => ({ focus: f, plan: samplePlan(engine, f, hours, engine.now) })),
  } satisfies SamplePlansView);
}
