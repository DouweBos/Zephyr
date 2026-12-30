import { useEffect } from "react";
import { ChevronRight, Loader2 } from "lucide-react";
import { rememberReturn, useSession } from "../auth/session";
import { dayOfInstant, shortWeekday } from "../lib/dates";
import { FOCUS_ORDER, FOCUS_SUMMARIES, FOCUS_TITLES, minutes, PHASE_TITLES } from "../lib/format";
import { Link } from "../lib/Link";
import { navigate, useRoute } from "../lib/router";
import { Empty, Failure, Page } from "../shell/states";
import { field, useProfile } from "../stores/profile";
import { useSamplePlans } from "../stores/views";
import { FOCUS_ICONS } from "../ui/icons";
import { Segmented } from "../ui/fields";
import { SessionCard } from "../ui/SessionCard";

export function SamplePlans() {
  return (
    <Page title="Sample plans" subtitle="What a cycle of Zephyr looks like for each focus. Start from one and make it yours.">
      {FOCUS_ORDER.map((f) => {
        const Icon = FOCUS_ICONS[f]!;
        return (
          <Link key={f} to={`/sample-plans/${f}`} className="card card-link row">
            <Icon size={24} style={{ color: "var(--accent)", flex: "none" }} aria-hidden="true" />
            <span className="grow">
              <h2>{FOCUS_TITLES[f]}</h2>
              <p className="secondary small">{FOCUS_SUMMARIES[f]}</p>
            </span>
            <ChevronRight size={18} className="secondary" aria-hidden="true" />
          </Link>
        );
      })}
    </Page>
  );
}

/** One focus's cycle at 5, 8 or 12 hours a week; starting it signs in, then onboards with that focus and time. */
export function SamplePlanDetail() {
  const { params } = useRoute();
  const focus = params.id!;
  const { data, error, loading, load, hours, setHours } = useSamplePlans();
  const signedIn = useSession((s) => s.status === "signedIn");
  const hasPlan = field(useProfile((s) => s.profile), "onboarded", false);
  // setHours asks again itself; this loads the first time only.
  useEffect(() => {
    if (!useSamplePlans.getState().data) void load();
  }, [load]);
  if (!FOCUS_TITLES[focus]) {
    return (
      <Page title="Sample plans">
        <Empty icon={null} title="No such plan" />
      </Page>
    );
  }
  const start = () => {
    const target = `/onboarding?focus=${focus}&hours=${hours}`;
    if (signedIn) navigate(target);
    else {
      rememberReturn(target);
      navigate("/sign-in");
    }
  };
  const plan = data?.plans.find((p) => p.focus === focus)?.plan;
  const actions = (
    <button type="button" className="button button-primary button-small" onClick={start}>
      {hasPlan ? "Switch to this plan" : "Start this plan"}
    </button>
  );
  return (
    <Page title={FOCUS_TITLES[focus]!} subtitle={FOCUS_SUMMARIES[focus]} actions={actions}>
      <Segmented
        label="Hours a week"
        value={hours}
        options={[5, 8, 12].map((h) => ({ value: h, title: `${h} hours` }))}
        onChange={setHours}
      />
      {error && !plan ? <Failure message="Workouts need a connection the first time." retry={() => void load()} /> : null}
      {!plan && !error ? (
        <p className="secondary row" aria-busy="true">
          <Loader2 size={16} className="spin" aria-hidden="true" /> Loading workouts
        </p>
      ) : null}
      {plan && !loading
        ? plan.weeks.map((w) => (
            <section key={w.start} className="stack" aria-label={`${PHASE_TITLES[w.phase]} week ${w.weekInCycle} of 4`}>
              <header className="row spread">
                <h2 className={`phase-${w.phase}`}>
                  {PHASE_TITLES[w.phase]} week {w.weekInCycle} of 4
                </h2>
                <span className="secondary small mono">{Math.round(w.targetTSS)} TSS · {minutes(w.sessions.reduce((t, s) => t + s.durationMinutes, 0))}</span>
              </header>
              <div className="stack" style={{ gap: 6 }}>
                {w.sessions.map((s) => (
                  <div key={s.id} className="row">
                    <span className="secondary small mono" style={{ width: 36, flex: "none" }}>
                      {shortWeekday(dayOfInstant(s.date))}
                    </span>
                    <div className="grow">
                      <SessionCard session={s} compact linkless />
                    </div>
                  </div>
                ))}
              </div>
            </section>
          ))
        : null}
    </Page>
  );
}
