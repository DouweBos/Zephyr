// Read routes the engine computes on demand: Today, Progress, achievements and the public sample plans.
import { ProgressRange, type ProgressView, type SamplePlansView, type StrengthView, type TodayView } from "@zephyr/api";
import { loadPurchases } from "../garage";
import {
  type Activity,
  closestStrength,
  plansStrength,
  strengthProgress,
  sessionOutlook,
  addedExtraMinutes,
  addedLoad,
  addedLoadMessage,
  assessRiderProfile,
  computeProgression,
  progressionAnswer,
  type ProgressionAnswer,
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
  activeBias,
  addSeconds,
  biasIsNeutral,
  breakDays,
  fitFatigueDays,
  fitnessTrend,
  type HourlyForecast,
  type Instant,
  nudgeNotesAhead,
  ongoingBreak,
  planStreak,
  thresholdHeartRate,
  timeInHeartRateZones,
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
import { sendToRiderLock } from "../riderLock";
import { HttpError, json } from "../http";
import { derive, engineContext, loadRider, type Rider } from "./state";
import { forecastFor } from "./weather";

const RECENT = 5;
/** An hour's endurance, and (opted in) a strength session of about 35 TSS, when Start has nothing planned (convention: Zephyr). */
const UNPLANNED_RIDE = "end-60";
const UNPLANNED_STRENGTH_TSS = 35;
/** How far ahead Today carries the hourly forecast: a ride started late still finds its hours. */
const FORECAST_AHEAD_S = 30 * 3600;
const COMING_UP = 3;
const FOCUSES: TrainingFocus[] = ["gettingStarted", "comeback", "allRound", "climbing", "sprint", "endurance"];

/** An activity without its per-second streams, for lists. */
function brief(a: Activity): Omit<Activity, "streams"> {
  const { streams: _, ...rest } = a;
  return rest;
}

export async function getToday(ctx: Ctx): Promise<Response> {
  const rider = await loadRider(ctx.env, ctx.userId, ctx.now);
  const forecast = rider.state.onboarded ? await forecastFor(ctx.env, rider.area) : [];
  // A new day moves the sending window: the day that came into it goes to the destinations and calendars.
  if (rider.state.onboarded) ctx.waitUntil(sendToRiderLock(ctx.env, ctx.userId, null, "deliver"));
  return json(todayView(rider, forecast));
}

/** Today: readiness and its advice, the day's sessions, weather swaps, the block, the week, form and what's coming. */
export function todayView(rider: Rider, forecast: HourlyForecast[]) {
  const { ctx: engine, state } = rider;
  const cal = engine.cal;
  const today = cal.startOfDay(engine.now);
  const d = derive(rider);
  const week = currentWeek(engine, state.plan);
  const sessions = state.plan.weeks.flatMap((w) => w.sessions);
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
  const outlook = sessionOutlook(engine, sessions, forecast, state.profile.weather).map(({ session, verdict }) => ({ sessionId: session.id, verdict }));
  const fromHour = addSeconds(engine.now, -3600);
  const untilTomorrow = addSeconds(engine.now, FORECAST_AHEAD_S);
  const move = week ? readinessMove(engine, week, engine.now, d.readiness?.level, state.profile) : undefined;
  const added = week ? addedLoad(engine, week, engine.now, d.feeling, d.readiness?.level, state.profile) : undefined;
  const progression = computeProgression(engine, rider.activities, state.plan, engine.now);
  const bias = state.profile.trainingBias ? activeBias(state.profile.trainingBias, cal.startOfWeek(engine.now)) : undefined;
  return {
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
    outlook,
    forecast: forecast.filter((h) => h.date >= fromHour && h.date <= untilTomorrow),
    areaName: rider.area?.name ?? null,
    health: rider.health ?? null,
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
    trend: fitnessTrend(d.series) ?? null,
    activeBias: bias && !biasIsNeutral(bias) ? bias : null,
    nudgeNotes: nudgeNotesAhead(engine, state.plan),
    ongoingBreak: ongoingBreak(state.profile) ?? null,
    breakDays: breakDays(engine, state.profile, engine.now),
    unplanned: {
      rideTemplateId: UNPLANNED_RIDE,
      strengthTemplateId: plansStrength(state.profile)
        ? (closestStrength(engine.lib, UNPLANNED_STRENGTH_TSS, week?.phase === "build" ? "maintenance" : "foundation")?.id ?? null)
        : null,
    },
  } satisfies TodayView;
}

const RANGE_DAYS: Record<ProgressRange, number | undefined> = { "4w": 28, "12w": 84, "1y": 365, all: undefined };
const ZONE_DAYS = 28;
const RECORD_DAYS = 28;
const TOTAL_DAYS = [7, 28, 365];
const FTP_HISTORY_WEEKS = 52;

/** Done and planned load per week from nine weeks back to two ahead, as the weekly load chart draws it. */
function weeklyLoad(rider: Rider, weeks = 12) {
  const { ctx, activities, state } = rider;
  const cal = ctx.cal;
  const current = cal.startOfWeek(ctx.now);
  const out: { start: Instant; done: number; planned: number }[] = [];
  for (let offset = -(weeks - 3); offset <= 2; offset++) {
    const start = cal.addDays(current, 7 * offset);
    const end = cal.addDays(start, 7);
    const done = activities.filter((a) => a.startDate >= start && a.startDate < end).reduce((t, a) => t + (a.tss ?? 0), 0);
    const week = state.plan.weeks.find((w) => cal.isSameDay(w.start, start));
    out.push({ start, done, planned: week ? weekPlannedTSS(week) : 0 });
  }
  return out;
}

/** Everything Progress and the apps' dashboard show: windowed by `range` where it says so, the rest fixed. */
export async function getProgress(ctx: Ctx): Promise<Response> {
  const range = ProgressRange.safeParse(ctx.url.searchParams.get("range") ?? "12w");
  if (!range.success) throw new HttpError("bad_request");
  return json(progressView(await loadRider(ctx.env, ctx.userId, ctx.now), range.data));
}

export function progressView(rider: Rider, range: ProgressRange) {
  const { ctx: engine, state, activities } = rider;
  const cal = engine.cal;
  const d = derive(rider);
  const days = RANGE_DAYS[range];
  const today = cal.startOfDay(engine.now);
  const start = days === undefined ? (activities[0]?.startDate ?? engine.now) : cal.addDays(today, -days);
  const since = (n: number) => addSeconds(engine.now, -n * 86_400);
  const inRange = activities.filter((a) => a.startDate >= start);
  const forecast = d.today ? fitnessForecast(engine, d.today, state.plan, undefined, d.fatigueDays) : [];
  const profile = state.profile;
  const handSet = profile.ftpOverride && profile.ftpSetAt ? { watts: profile.ftpOverride, date: profile.ftpSetAt } : undefined;
  const known = profile.ftpOverride ?? (d.eFTP > 0 ? d.eFTP : undefined);
  const plannedSteps = (a: Activity) => {
    const session = a.plannedSessionID ? sessionById(state.plan, a.plannedSessionID) : undefined;
    const template = session && isRideKind(session.kind) ? engine.lib.template(templateIdOf(session.kind)) : undefined;
    return template ? stepsFor(template, "indoor") : undefined;
  };
  const weeks = weeklyLoad(rider);
  const thisWeek = cal.startOfWeek(engine.now);
  const streakWeeks = weeklyLoad(rider, 26).filter((w) => w.start < thisWeek);
  const ftpHistory = eftpHistory(engine, activities, FTP_HISTORY_WEEKS, engine.now);
  return {
    range,
    fitness: d.series.filter((p) => p.date >= start),
    forecast,
    trend: fitnessTrend(d.series) ?? null,
    fatigueDays: d.fatigueDays,
    fittedFatigueDays: fitFatigueDays(engine, activities) ?? null,
    powerCurve: curveSince(activities, start),
    powerCurve90: curveSince(activities, since(90)),
    powerCurveAllTime: curveSince(activities, "0001-01-01T00:00:00Z"),
    riderProfile: assessRiderProfile(activities, profile.weightKg, known, engine.now, profile.sex, handSet),
    ftp: d.ftp,
    estimate: estimateCriticalPowerFrom(engine, activities),
    ftpHistory: ftpHistory.map(([date, eftp]) => ({ date, eftp })),
    prediction:
      predictFTP(engine, d.ftp, eftpHistory(engine, activities, 16, engine.now), d.series, forecast, predictionTuning(profile.ftpPredictions ?? [])) ??
      null,
    weeklyLoad: weeks.map((w) => ({ start: engine.cal.day(w.start), tss: w.done, plannedTSS: w.planned })),
    weekStreak: planStreak(streakWeeks),
    totals: summaryTotals(activities, start, engine.now),
    totalsByDays: Object.fromEntries(TOTAL_DAYS.map((n) => [String(n), summaryTotals(activities, since(n), addSeconds(engine.now, 1))])),
    zones: timeInZones(inRange, d.ftp, plannedSteps),
    zones28: timeInZones(activities.filter((a) => a.startDate >= since(ZONE_DAYS)), d.ftp, plannedSteps),
    heartRateZones28: timeInHeartRateZones(activities.filter((a) => a.startDate >= since(ZONE_DAYS)), thresholdHeartRate(profile)),
    bests: powerRecords(activities, start),
    records28: powerRecords(activities, since(RECORD_DAYS)),
  } satisfies ProgressView;
}

/** The rider's strength history and next targets, for the player (cached, so a session starts offline), Library and Progress. */
export async function getStrength(ctx: Ctx): Promise<Response> {
  const { ctx: engine, state, activities } = await loadRider(ctx.env, ctx.userId, ctx.now);
  return json(strengthProgress(engine.lib, activities, state.profile.equipment, engine.now) satisfies StrengthView);
}

export async function getAchievements(ctx: Ctx): Promise<Response> {
  const [rider, purchases] = await Promise.all([loadRider(ctx.env, ctx.userId, ctx.now), loadPurchases(ctx.env, ctx.userId)]);
  const progression = computeProgression(rider.ctx, rider.activities, rider.state.plan, rider.ctx.now);
  await ctx.env.DB.prepare(
    `INSERT INTO progression (user_id, state, updated_at) VALUES (?, ?, ?)
     ON CONFLICT(user_id) DO UPDATE SET state = excluded.state, updated_at = excluded.updated_at`,
  )
    .bind(ctx.userId, JSON.stringify(progression), ctx.now)
    .run();
  return json(progressionAnswer(rider.ctx, progression, rider.activities, rider.ctx.now, undefined, purchases) satisfies ProgressionAnswer);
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
