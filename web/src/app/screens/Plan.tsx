import { type DragEvent, useEffect, useState } from "react";
import { BookOpen, CalendarPlus, LayoutList, MoreHorizontal, RefreshCw, Send, SlidersHorizontal, BedDouble, Ellipsis } from "lucide-react";
import { addDays, mondayOf, shortDate, shortWeekday, today } from "../lib/dates";
import { hours, PHASE_TITLES } from "../lib/format";
import { Link } from "../lib/Link";
import { navigate } from "../lib/router";
import { nudgeSentence } from "../lib/nudges";
import type { TrainingBias } from "../lib/engine";
import { Empty, Failure, Page, Skeleton } from "../shell/states";
import { sessionInfo, useCatalog } from "../stores/catalog";
import { useConnections } from "../stores/connections";
import { type PlanSession, usePlan } from "../stores/plan";
import { field, useProfile } from "../stores/profile";
import { Menu } from "../ui/Menu";
import { SessionCard } from "../ui/SessionCard";
import { moveTargets, sessionMenu } from "../ui/sessionActions";

export function Plan() {
  const { plan, error, load, run, busy } = usePlan();
  const profile = useProfile((s) => s.profile);
  const nudges = nudgeSentence(field<TrainingBias | null>(profile, "trainingBias", null));
  const sending = useConnections((s) => s.busy === "send");
  useEffect(() => {
    if (!plan) void load();
  }, [plan, load]);

  const actions = (
    <Menu
      label="Plan actions"
      trigger={<MoreHorizontal size={18} aria-hidden="true" />}
      groups={[
        {
          entries: [
            { label: "Re-plan from my rides", icon: <RefreshCw size={16} aria-hidden="true" />, onSelect: () => void run({ kind: "replanFromRides" }), disabled: busy !== null },
            { label: "Ease the next days", icon: <BedDouble size={16} aria-hidden="true" />, onSelect: () => void run({ kind: "ease" }), disabled: busy !== null },
            { label: "Send workouts", icon: <Send size={16} aria-hidden="true" />, onSelect: () => void useConnections.getState().sendWeek(), disabled: sending },
            { label: "Shape your training", icon: <SlidersHorizontal size={16} aria-hidden="true" />, onSelect: () => navigate("/plan/shape") },
          ],
        },
        {
          entries: [
            { label: "Library", icon: <BookOpen size={16} aria-hidden="true" />, onSelect: () => navigate("/library") },
            { label: "Sample plans", icon: <LayoutList size={16} aria-hidden="true" />, onSelect: () => navigate("/sample-plans") },
          ],
        },
      ]}
    />
  );

  if (!plan) {
    return (
      <Page title="Plan" actions={actions}>
        {error ? <Failure message={error} retry={() => void load()} /> : <Skeleton height={360} count={2} />}
      </Page>
    );
  }
  const monday = mondayOf(today());
  const weeks = plan.weeks.filter((w) => w.start >= monday).slice(0, 4);
  if (weeks.length === 0) {
    return (
      <Page title="Plan" actions={actions}>
        <Empty icon={<CalendarPlus size={28} className="secondary" aria-hidden="true" />} title="No plan yet">
          <button type="button" className="button button-primary" onClick={() => navigate("/onboarding")}>
            Build my plan
          </button>
        </Empty>
      </Page>
    );
  }
  return (
    <Page title="Plan" actions={actions} wide>
      {nudges ? (
          <div className="banner tone-accent">
            <SlidersHorizontal size={18} aria-hidden="true" />
            <span className="grow">Shaped: {nudges}</span>
            <Link to="/plan/shape">Change</Link>
          </div>
        ) : null}
      <div className="weeks columns">
        {weeks.map((w) => (
          <Week key={w.start} start={w.start} phase={w.phase} weekInCycle={w.weekInCycle} sessions={plan.sessions.filter((s) => s.date >= w.start && s.date <= addDays(w.start, 6))} />
        ))}
      </div>
      <p className="secondary small">Zephyr plans four weeks ahead and keeps rolling: each week re-plans from what you rode, how you feel and the weather.</p>
    </Page>
  );
}

function Week({ start, phase, weekInCycle, sessions }: { start: string; phase: string; weekInCycle: number; sessions: PlanSession[] }) {
  const thisWeek = start === mondayOf(today());
  const tss = sessions.filter((s) => s.session.status !== "skipped").reduce((t, s) => t + s.session.plannedTSS, 0);
  const mins = sessions.filter((s) => s.session.status !== "skipped").reduce((t, s) => t + s.session.durationMinutes, 0);
  const title = thisWeek ? "This week" : `Week of ${shortDate(start)}`;
  return (
    <section className="stack" aria-label={title}>
      <header className="row spread wrap">
        <div>
          <h2>{title}</h2>
          <span className={`small phase-${phase}`}>
            {PHASE_TITLES[phase]} · week {weekInCycle} of 4
          </span>
        </div>
        <span className="secondary small mono">
          {Math.round(tss)} TSS · {hours(mins * 60)}
        </span>
      </header>
      <div className="panel">
        {Array.from({ length: 7 }, (_, i) => addDays(start, i)).map((day) => (
          <Day key={day} day={day} sessions={sessions.filter((s) => s.date === day)} draggable={thisWeek} />
        ))}
      </div>
    </section>
  );
}

function Day({ day, sessions, draggable }: { day: string; sessions: PlanSession[]; draggable: boolean }) {
  const { run, busy } = usePlan();
  const actions = usePlan((s) => s.plan?.actions);
  const library = useCatalog((s) => s.library);
  const [over, setOver] = useState(false);
  const isToday = day === today();
  const canDrop = draggable && day >= today();
  const drop = (e: DragEvent) => {
    e.preventDefault();
    setOver(false);
    const id = e.dataTransfer.getData("text/zephyr-session");
    const from = e.dataTransfer.getData("text/zephyr-day");
    if (id && from !== day && moveTargets(actions?.[id]).includes(day)) void run({ kind: "move", sessionId: id, to: day });
  };
  return (
    <div
      className={`day-row${isToday ? " today" : ""}${over ? " drop-target" : ""}`}
      onDragOver={canDrop ? (e) => { e.preventDefault(); setOver(true); } : undefined}
      onDragLeave={canDrop ? () => setOver(false) : undefined}
      onDrop={canDrop ? drop : undefined}
    >
      <div className="day-label" aria-label={isToday ? `Today, ${shortWeekday(day)} ${shortDate(day)}` : undefined}>
        <strong>{shortWeekday(day)}</strong>
        <span className="secondary mono">{shortDate(day)}</span>
      </div>
      <div className="day-sessions">
        {sessions.length === 0 ? <span className="secondary small">Rest</span> : null}
        {sessions.map(({ id, session }) => {
          const info = sessionInfo(library, session);
          const planned = session.status === "planned";
          const groups = sessionMenu({ id, planned, actions: actions?.[id], run: (op) => void run(op) });
          return (
            <div
              key={id}
              draggable={draggable && planned && busy === null}
              onDragStart={(e) => {
                e.dataTransfer.setData("text/zephyr-session", id);
                e.dataTransfer.setData("text/zephyr-day", day);
                e.dataTransfer.effectAllowed = "move";
              }}
            >
              <SessionCard
                session={session}
                busy={busy === id}
                compact
                trailing={groups.length > 0 ? <Menu label={`Actions for ${info.name}`} trigger={<Ellipsis size={16} aria-hidden="true" />} groups={groups} /> : undefined}
              />
            </div>
          );
        })}
      </div>
    </div>
  );
}
