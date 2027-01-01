import { useEffect } from "react";
import type { StrengthView } from "@zephyr/api";
import { Laptop } from "lucide-react";
import { useSession } from "../auth/session";
import { dayOfInstant, longDate } from "../lib/dates";
import { EQUIPMENTS, FOCUS_TITLES, PATTERN_TITLES, PHASE_TITLES, kg, prescriptionText, sessionEquipment, sessionSets, setText, variantFor } from "../lib/strength";
import { minutes } from "../lib/format";
import { Link } from "../lib/Link";
import { useRoute } from "../lib/router";
import { Empty, Failure, Page, Skeleton } from "../shell/states";
import { useCatalog } from "../stores/catalog";
import { useStrength } from "../stores/strength";
import { EQUIPMENT_TITLES } from "../ui/fields";
import { Metric } from "../ui/TodayCards";
import { useChosenEquipment } from "./StrengthLibrary";

type Target = StrengthView["next"][string][string];

/** Signed in, the rider's last sets and next targets; signed out, nothing to ask for. */
function useStrengthView(): StrengthView | null {
  const signedIn = useSession((s) => s.status === "signedIn");
  const data = useStrength((s) => s.data);
  useEffect(() => {
    if (signedIn && !useStrength.getState().data) void useStrength.getState().load();
  }, [signedIn]);
  return signedIn ? data : null;
}

function LoadingOrFailure({ title }: { title: string }) {
  const { error, load } = useCatalog();
  return <Page title={title}>{error ? <Failure message="Workouts need a connection." retry={() => void load()} /> : <Skeleton count={2} />}</Page>;
}

/** "Next 6 × 22.5 kg", "Next 12 reps" or "Next 50 s"; nothing before a first time. */
function targetText(t: Target | undefined, isTimed: boolean): string | null {
  if (!t || t.reason === "start") return null;
  const amount = isTimed ? `${t.reps} s` : t.weightKg ? `${t.reps} × ${kg(t.weightKg)}` : `${t.reps} reps`;
  return `Next ${amount}${t.reason === "harderVariant" ? " · try a harder variant" : ""}`;
}

/** A strength session from the library: its exercises for the equipment chosen and, signed in, the next targets. */
export function StrengthSessionDetail() {
  const { params } = useRoute();
  const library = useCatalog((s) => s.library);
  const chosen = useChosenEquipment();
  const view = useStrengthView();
  if (!library) return <LoadingOrFailure title="Strength session" />;
  const session = library.strengthSession(params.sessionId!);
  if (!session) {
    return (
      <Page title="Strength session">
        <Empty icon={null} title="Session not found" />
      </Page>
    );
  }
  const equipment = sessionEquipment(session, chosen);
  // Targets are worked out for where the rider trains; another equipment's weights wouldn't carry over.
  const targets = view && view.equipment === equipment ? view.next[session.id] : undefined;
  return (
    <Page title={session.name} subtitle={`${FOCUS_TITLES[session.focus]} · ${PHASE_TITLES[session.phase]}`}>
      <p className="secondary">{session.summary}</p>
      <section className="card">
        <div className="metrics">
          <Metric value={minutes(session.durationMinutes)} label="Length" />
          <Metric value={String(Math.round(session.tss))} label="TSS" />
          <Metric value={String(sessionSets(session))} label="Sets" />
        </div>
      </section>
      <section className="card stack">
        <h2>Exercises · {EQUIPMENT_TITLES[equipment]}</h2>
        <ol className="steps">
          {session.exercises.map((p) => {
            const variant = variantFor(library.exercise(p.exerciseID), equipment);
            const next = targetText(targets?.[p.exerciseID], p.isTimed);
            return (
              <li key={p.exerciseID} style={{ gridTemplateColumns: "1fr auto" }}>
                <span>
                  <Link to={`/library/exercises/${encodeURIComponent(p.exerciseID)}?equipment=${equipment}`}>
                    <strong>{variant?.name ?? p.exerciseID}</strong>
                  </Link>
                  {variant?.cue ? <div className="secondary small">{variant.cue}</div> : null}
                  {next ? <div className="small mono">{next}</div> : null}
                </span>
                <span className="mono" style={{ textAlign: "right" }}>
                  {prescriptionText(p)}
                  <div className="secondary small">
                    RPE {p.rpe} · {p.restSec} s rest
                  </div>
                </span>
              </li>
            );
          })}
        </ol>
      </section>
      {/* The web has no strength player (web-app.md): the session starts in the apps. */}
      <p className="secondary small row">
        <Laptop size={16} aria-hidden="true" /> Start it in Zephyr on your Mac or iPhone.
      </p>
    </Page>
  );
}

/** One exercise: every variant with its cue (the chosen one first), the last time it was done and the sessions using it. */
export function StrengthExerciseDetail() {
  const { params } = useRoute();
  const library = useCatalog((s) => s.library);
  const chosen = useChosenEquipment();
  const view = useStrengthView();
  if (!library) return <LoadingOrFailure title="Exercise" />;
  const exercise = library.exercise(params.exerciseId!);
  if (!exercise) {
    return (
      <Page title="Exercise">
        <Empty icon={null} title="Exercise not found" />
      </Page>
    );
  }
  const order = [chosen, ...EQUIPMENTS.filter((e) => e !== chosen)].filter((e) => exercise.variants[e]);
  const last = view?.last[exercise.id];
  const sessions = library.sessionsUsing(exercise.id);
  return (
    <Page title={variantFor(exercise, chosen)?.name ?? exercise.id} subtitle={PATTERN_TITLES[exercise.pattern]}>
      <section className="card stack">
        <h2>Variants</h2>
        <ul className="steps">
          {order.map((e) => {
            const v = exercise.variants[e]!;
            return (
              <li key={e} style={{ gridTemplateColumns: "1fr auto" }}>
                <span>
                  <strong>{v.name}</strong>
                  <div className="secondary small">{v.cue}</div>
                </span>
                <span className="secondary small">{EQUIPMENT_TITLES[e]}</span>
              </li>
            );
          })}
        </ul>
      </section>
      {last && view ? (
        <section className="card stack" aria-label="Last time">
          <div className="row spread wrap">
            <h2>Last time</h2>
            <span className="secondary small">
              {longDate(dayOfInstant(last.performedAt))} · {EQUIPMENT_TITLES[view.equipment]}
            </span>
          </div>
          <p className="mono">{last.sets.map((s) => setText(s, last.isTimed)).join(", ")}</p>
        </section>
      ) : null}
      {sessions.length > 0 ? (
        <>
          <h2 className="section-title">Sessions with it</h2>
          <div className="panel">
            {sessions.map((s) => (
              <Link key={s.id} to={`/library/strength/${encodeURIComponent(s.id)}?equipment=${chosen}`} className="form-row card-link">
                <span className="grow">
                  <strong>{s.name}</strong>
                  <div className="secondary small">{FOCUS_TITLES[s.focus]}</div>
                </span>
                <span className="secondary small mono" style={{ flex: "none" }}>
                  {minutes(s.durationMinutes)}
                </span>
              </Link>
            ))}
          </div>
        </>
      ) : null}
    </Page>
  );
}
