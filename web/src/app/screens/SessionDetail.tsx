import { useEffect, useState } from "react";
import type { ActivityDetail, ZwoFile } from "@zephyr/api";
import { Bike, CheckCircle2, ChevronRight, Download, Laptop, Repeat, Send, Undo2 } from "lucide-react";
import { api } from "../lib/api";
import { dayOfInstant, longDate, weekday } from "../lib/dates";
import { download, safeFileName } from "../lib/download";
import { CATEGORY_TITLES, type PlannedSession } from "../lib/engine";
import { clock, minutes } from "../lib/format";
import { Link } from "../lib/Link";
import { useRoute } from "../lib/router";
import { Empty, Failure, Page, Skeleton } from "../shell/states";
import { sessionInfo, useCatalog } from "../stores/catalog";
import { selectProviders, useSession } from "../auth/session";
import { useConnections } from "../stores/connections";
import { findSession, usePlan } from "../stores/plan";
import { field, useProfile } from "../stores/profile";
import { toast } from "../stores/toast";
import { useToday } from "../stores/views";
import { Menu } from "../ui/Menu";
import { EQUIPMENT_TITLES, Segmented } from "../ui/fields";
import { HowItWent } from "../ui/HowItWent";
import { Metric } from "../ui/TodayCards";
import { sessionMenu } from "../ui/sessionActions";
import { StepList, WorkoutProfile } from "../ui/WorkoutProfile";
import { SwapForOwnSheet } from "./SwapForOwnSheet";
import { OUTDOOR_CUES } from "../ui/cues";

export function SessionDetail() {
  const { params } = useRoute();
  const { plan, error, load } = usePlan();
  const ftp = useToday((s) => s.data?.ftp);
  useEffect(() => {
    if (!plan) void load();
    if (!useToday.getState().data) void useToday.getState().load({ silent: true });
  }, [plan, load]);
  if (!plan) {
    return <Page title="Session">{error ? <Failure message={error} retry={() => void load()} /> : <Skeleton height={200} count={2} />}</Page>;
  }
  const found = findSession(plan, params.id!);
  if (!found) {
    return (
      <Page title="Session">
        <Empty icon={null} title="Session not found">
          <p className="secondary">The plan changed and this session isn't in it any more.</p>
        </Empty>
      </Page>
    );
  }
  return <Detail id={found.id} day={found.date} session={found.session} ftp={ftp} />;
}

/** The backend writes the .zwo at the rider's FTP. */
async function shareZwo(workoutId: string, name: string) {
  try {
    const file = await api<ZwoFile>(`/workouts/${encodeURIComponent(workoutId)}/zwo`);
    download(`${safeFileName(name)}.zwo`, file.xml, "application/xml");
  } catch {
    toast("The .zwo needs a connection.", "danger");
  }
}

function Detail({ id, day, session, ftp }: { id: string; day: string; session: PlannedSession; ftp?: number }) {
  const library = useCatalog((s) => s.library);
  const { run, busy } = usePlan();
  const profile = useProfile((s) => s.profile);
  const info = sessionInfo(library, session);
  const [variant, setVariant] = useState<"indoor" | "outdoor">(info.variant ?? "indoor");
  const [swapping, setSwapping] = useState(false);
  const planned = session.status === "planned";
  const template = info.template;
  const served = template?.[variant];
  const steps = served?.steps ?? [];
  // The plan's own numbers for the variant it planned; the other variant as the catalog scores it.
  const asPlanned = !served || variant === info.variant;
  const category = info.category ? CATEGORY_TITLES[info.category as keyof typeof CATEGORY_TITLES] : info.isRide ? "Ride" : "Strength";
  const sessionActions = usePlan((s) => s.plan?.actions[id]);
  const groups = sessionMenu({ id, planned, actions: sessionActions, run: (op) => void run(op) });

  const actions = (
    <>
      {template ? (
        <button
          type="button"
          className="button button-secondary button-small"
          onClick={() => void shareZwo(template.id, template.name)}
        >
          <Download size={16} aria-hidden="true" /> Share as .zwo
        </button>
      ) : null}
      {planned && info.isRide ? <SendButtons sessionId={id} /> : null}
      {planned && info.isRide ? (
        <button type="button" className="button button-secondary button-small" onClick={() => setSwapping(true)}>
          <Repeat size={16} aria-hidden="true" /> Swap for your own workout
        </button>
      ) : null}
      {groups.length > 0 ? <Menu label="Session actions" trigger={<span aria-hidden="true">•••</span>} groups={groups} /> : null}
    </>
  );

  return (
    <Page title={info.name} subtitle={`${longDate(day)} · ${category}`} actions={actions}>
      {template?.summary ? <p className="secondary">{template.summary}</p> : null}
      <section className="card">
        <div className="metrics">
          <Metric value={minutes(asPlanned ? session.durationMinutes : Math.round(served.durationSec / 60))} label="Duration" />
          <Metric value={String(Math.round(asPlanned ? session.plannedTSS : served.tss))} label="TSS" />
          {served ? <Metric value={served.intensityFactor.toFixed(2)} label="Intensity factor" /> : null}
        </div>
      </section>
      {session.swap ? <SwapBanner session={session} busy={busy === id} onUndo={() => void run({ kind: "undoSwap", sessionId: id })} /> : null}
      {session.status === "completed" && session.activityID ? <DoneCard activityId={session.activityID} /> : null}
      {planned && info.isRide ? (
        <div>
          <Link to={`/ride?session=${encodeURIComponent(id)}`} className="button button-primary">
            <Bike size={16} aria-hidden="true" /> Ride it
          </Link>
        </div>
      ) : planned ? (
        <p className="secondary small row">
          <Laptop size={16} aria-hidden="true" /> Do it with Zephyr on your Mac or iPhone.
        </p>
      ) : null}
      {template ? (
        <section className="card stack">
          <div className="row spread wrap">
            <h2>Workout</h2>
            <Segmented label="Where" value={variant} options={[{ value: "outdoor", title: "Outdoor" }, { value: "indoor", title: "Indoor" }]} onChange={setVariant} />
          </div>
          <WorkoutProfile steps={steps} ftp={ftp} />
          <StepList steps={steps} ftp={ftp} />
          {variant === "outdoor" && info.category ? (
            <p className="secondary small">
              <strong>Where to ride it:</strong> {OUTDOOR_CUES[info.category]}
            </p>
          ) : null}
        </section>
      ) : null}
      {!info.isRide ? <Exercises templateId={info.templateId} equipment={field(profile, "equipment", "home")} /> : null}
      {swapping ? <SwapForOwnSheet sessionId={id} onClose={() => setSwapping(false)} /> : null}
    </Page>
  );
}

/** Send to Garmin (and each other connected service that takes workouts): this ride on its day, as planned. */
function SendButtons({ sessionId }: { sessionId: string }) {
  const providers = useSession(selectProviders);
  const { links, load, busy, sendSession } = useConnections();
  useEffect(() => {
    if (!links) void load();
  }, [links, load]);
  const destinations = providers.filter((p) => p.capabilities.includes("workouts") && links?.some((l) => l.id === p.id && l.connected));
  return (
    <>
      {destinations.map((p) => (
        <button
          key={p.id}
          type="button"
          className="button button-secondary button-small"
          disabled={busy !== null}
          aria-busy={busy === `send-${p.id}`}
          onClick={() => void sendSession(sessionId, p.id)}
        >
          <Send size={16} aria-hidden="true" /> Send to {p.name}
        </button>
      ))}
    </>
  );
}

function SwapBanner({ session, busy, onUndo }: { session: PlannedSession; busy: boolean; onUndo: () => void }) {
  const library = useCatalog((s) => s.library);
  const swap = session.swap!;
  const original = sessionInfo(library, { ...session, kind: swap.originalKind }).name;
  const text =
    swap.kind === "custom"
      ? `Your own workout instead of ${original}.`
      : swap.kind === "move" && swap.reason === "Moved by you"
        ? `Moved by you from ${weekday(dayOfInstant(swap.originalDate))}.`
        : `${original} swapped: ${swap.reason}.`;
  return (
    <div className="banner tone-warning">
      <Repeat size={18} aria-hidden="true" />
      <span className="grow">{text}</span>
      <button type="button" className="button button-secondary button-small" onClick={onUndo} disabled={busy}>
        <Undo2 size={16} aria-hidden="true" /> Undo
      </button>
    </div>
  );
}

/** The ride that completed the session, then How it went when the backend could judge it. */
function DoneCard({ activityId }: { activityId: string }) {
  const [activity, setActivity] = useState<ActivityDetail | null>(null);
  useEffect(() => {
    api<ActivityDetail>(`/activities/${encodeURIComponent(activityId)}`)
      .then(setActivity)
      .catch(() => setActivity(null));
  }, [activityId]);
  return (
    <>
      <section className="card stack" style={{ borderColor: "var(--success)" }}>
        <div className="card-title">
          <CheckCircle2 size={20} className="done-check" aria-hidden="true" />
          <h2>Done</h2>
        </div>
        {activity ? (
          <div className="metrics">
            <Metric value={clock(activity.durationSec)} label="Time" />
            {activity.tss ? <Metric value={String(Math.round(activity.tss))} label="TSS" /> : null}
            {activity.normalizedPower ? <Metric value={`${Math.round(activity.normalizedPower)} W`} label="NP" /> : null}
            {activity.avgHeartRate ? <Metric value={`${Math.round(activity.avgHeartRate)} bpm`} label="Heart rate" /> : null}
          </div>
        ) : (
          <p className="secondary small">Ridden.</p>
        )}
        <Link to={`/activities/${encodeURIComponent(activityId)}`} className="row card-link small">
          <span className="grow">View the activity</span>
          <ChevronRight size={16} className="secondary" aria-hidden="true" />
        </Link>
      </section>
      {activity?.review && activity.sport !== "strength" ? <HowItWent review={activity.review} /> : null}
    </>
  );
}

function Exercises({ templateId, equipment }: { templateId: string; equipment: "gym" | "home" | "none" }) {
  const library = useCatalog((s) => s.library);
  const template = library?.strengthSession(templateId);
  if (!template) return null;
  return (
    <section className="card stack">
      <h2>Exercises · {EQUIPMENT_TITLES[equipment]}</h2>
      <p className="secondary small">{template.summary}</p>
      <ol className="steps">
        {template.exercises.map((p) => {
          const variant = library?.exercise(p.exerciseID)?.variants[equipment] ?? library?.exercise(p.exerciseID)?.variants.none;
          return (
            <li key={p.exerciseID} style={{ gridTemplateColumns: "1fr auto" }}>
              <span>
                <strong>{variant?.name ?? p.exerciseID}</strong>
                {variant?.cue ? <div className="secondary small">{variant.cue}</div> : null}
              </span>
              <span className="mono" style={{ textAlign: "right" }}>
                {p.sets} × {p.reps}
                {p.isTimed ? " s" : ""}
                <div className="secondary small">{p.restSec} s rest</div>
              </span>
            </li>
          );
        })}
      </ol>
    </section>
  );
}
