// How a ridden session went, for the activity detail and a ride's upload answer: its compliance (judged on upload for a
// workout ridden in Zephyr, scored here from an imported ride's power) and what the week does about it.
import type { SessionReviewView } from "@zephyr/api";
import { type Activity, type PlannedSession, scoreImported, verdict, type WorkoutCompliance } from "@zephyr/engine";
import { derive, type Rider } from "./state";

export function sessionReview(rider: Rider, activity: Activity): SessionReviewView | null {
  const sessions = rider.state.plan.weeks.flatMap((w) => w.sessions);
  const session: PlannedSession | undefined =
    sessions.find((s) => s.activityID === activity.id) ??
    (activity.plannedSessionID ? sessions.find((s) => s.id === activity.plannedSessionID) : undefined);
  if (!session) return null;
  let compliance = (activity.compliance as WorkoutCompliance | undefined) ?? null;
  if (!compliance && activity.source !== "zephyr" && "ride" in session.kind) {
    const template = rider.ctx.lib.template(session.kind.ride.templateID);
    if (template) compliance = scoreImported(activity, template, session.kind.ride.variant, derive(rider).ftp, session.plannedTSS) ?? null;
  }
  return { sessionId: session.id, verdict: verdict(activity, session), compliance };
}
