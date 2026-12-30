import { useEffect, useMemo, useState } from "react";
import { ChevronRight, Dumbbell, Flame, Gauge, Minus, Plus, Route, ShieldHalf, Wind } from "lucide-react";
import { addDays, dayOfInstant, mondayOf, shortWeekday, shortDate, today } from "../lib/dates";
import {
  amountLabel,
  amountRange,
  biasAmount,
  biasIntensity,
  focusHasIntensity,
  intensityLabel,
  makeBias,
  NUDGE_FOCUSES,
  NUDGE_TITLES,
  type NudgeFocus,
  type TrainingBias,
} from "../lib/engine";
import { Link } from "../lib/Link";
import { Page, Skeleton } from "../shell/states";
import { usePlan } from "../stores/plan";
import { field, useProfile } from "../stores/profile";
import { Segmented } from "../ui/fields";

const ICONS: Record<NudgeFocus, typeof Route> = { endurance: Route, threshold: Gauge, vo2max: Wind, anaerobic: Flame, strength: Dumbbell };
const SUMMARIES: Record<NudgeFocus, string> = {
  endurance: "Longer long rides and shorter intervals, at the same weekly load.",
  threshold: "Sustained efforts just under and at your FTP.",
  vo2max: "Hard efforts of a few minutes.",
  anaerobic: "Short maximal efforts and sprints.",
  strength: "Strength sessions off the bike.",
};

type Change = { day: string; before: string[]; after: string[]; sessionId?: string };
type Outcome = { changes: Change[]; heldBack: string[] };

/** More or less of each kind of training, applied by the planner as one shape op. */
export function Shape() {
  const profile = useProfile((s) => s.profile);
  const { plan, load, run, busy } = usePlan();
  const saved = useMemo(() => field<TrainingBias>(profile, "trainingBias", { nudges: {} }), [profile]);
  const [draft, setDraft] = useState<TrainingBias>(saved);
  const [duration, setDuration] = useState<"block" | "untilChanged">(() =>
    Object.keys(saved.nudges).length > 0 && Object.values(saved.nudges).every((n) => n?.until === undefined) ? "untilChanged" : "block",
  );
  const [outcome, setOutcome] = useState<Outcome | null>(null);
  useEffect(() => {
    if (!plan) void load();
  }, [plan, load]);

  const edited = JSON.stringify(stripUntil(makeBias(draft.nudges))) !== JSON.stringify(stripUntil(makeBias(saved.nudges)));
  const neutral = Object.keys(makeBias(saved.nudges).nudges).length === 0;
  // The backend answers the days it rewrote in the next two weeks and what the plan's rules held back.
  const apply = async (bias: TrainingBias | null) => {
    const result = await run({ kind: "shape", bias });
    if (!result) return;
    setOutcome({
      changes: (result.days ?? []).map((d) => ({ day: dayOfInstant(d.date), before: d.before, after: d.after, ...(d.sessionID ? { sessionId: d.sessionID } : {}) })),
      heldBack: bias ? (result.heldBack ?? []) : [],
    });
  };
  const withUntil = (): TrainingBias => {
    const bias = makeBias(draft.nudges);
    if (duration === "untilChanged") return stripUntil(bias);
    const week = plan?.weeks.find((w) => w.start === mondayOf(today()));
    const end = addDays(mondayOf(today()), (5 - (week?.weekInCycle ?? 1)) * 7);
    const until = new Date(`${end}T00:00:00`).toISOString().replace(/\.\d{3}Z$/, "Z");
    return { nudges: Object.fromEntries(Object.entries(bias.nudges).map(([f, n]) => [f, { ...n, until }])) };
  };
  const step = (focus: NudgeFocus, which: "amount" | "intensity", delta: number) => {
    const n = draft.nudges[focus] ?? { amount: 0, intensity: 0 };
    const range = which === "amount" ? amountRange(focus) : ([-2, 2] as const);
    const value = Math.min(range[1], Math.max(range[0], n[which] + delta));
    setDraft({ nudges: { ...draft.nudges, [focus]: { ...n, [which]: value } } });
  };

  if (!profile) return <Skeleton count={3} />;
  const actions = (
    <>
      <button type="button" className="button button-plain button-small" disabled={neutral || busy !== null} onClick={() => void apply(null).then(() => setDraft({ nudges: {} }))}>
        Back to my focus
      </button>
      <button type="button" className="button button-primary button-small" disabled={!edited || busy !== null} onClick={() => void apply(withUntil())}>
        Apply
      </button>
    </>
  );
  return (
    <Page title="Shape your training" actions={actions}>
      <p className="secondary">Nudge how much of each kind of training you get. Zephyr keeps your weekly load, rest days and recovery weeks, and says when a rule holds a nudge back.</p>
      {outcome ? <WhatChanged outcome={outcome} /> : null}
      {NUDGE_FOCUSES.map((focus) => {
        const Icon = ICONS[focus];
        const amount = biasAmount(draft, focus);
        const hard = biasIntensity(draft, focus);
        const [lo, hi] = amountRange(focus);
        return (
          <section key={focus} className="card stack" aria-label={NUDGE_TITLES[focus]}>
            <div className="card-title">
              <Icon size={20} className="secondary" aria-hidden="true" />
              <div>
                <h2>{NUDGE_TITLES[focus]}</h2>
                <p className="secondary small">{SUMMARIES[focus]}</p>
              </div>
            </div>
            <Stepper label="How much" value={amountLabel(focus, amount)} set={amount !== 0} canDown={amount > lo} canUp={amount < hi} onStep={(d) => step(focus, "amount", d)} />
            {focusHasIntensity(focus) ? (
              <Stepper label="How hard" value={intensityLabel(hard)} set={hard !== 0} canDown={hard > -2} canUp={hard < 2} onStep={(d) => step(focus, "intensity", d)} />
            ) : null}
          </section>
        );
      })}
      <section className="card stack">
        <h2>How long</h2>
        <Segmented label="How long" value={duration} options={[{ value: "block", title: "This block" }, { value: "untilChanged", title: "Until I change it" }]} onChange={setDuration} />
        <p className="secondary small">{duration === "block" ? "The nudges end with this four-week block." : "The nudges stay until you change them."}</p>
      </section>
    </Page>
  );
}

function stripUntil(bias: TrainingBias): TrainingBias {
  return { nudges: Object.fromEntries(Object.entries(bias.nudges).map(([f, n]) => [f, { amount: n!.amount, intensity: n!.intensity }])) };
}

function Stepper({ label, value, set, canDown, canUp, onStep }: { label: string; value: string; set: boolean; canDown: boolean; canUp: boolean; onStep: (d: number) => void }) {
  return (
    <div className="row spread">
      <span className="small">{label}</span>
      <div className="row" role="group" aria-label={label}>
        <button type="button" className="icon-button" disabled={!canDown} onClick={() => onStep(-1)} aria-label={`${label}: less`}>
          <Minus size={16} aria-hidden="true" />
        </button>
        <span aria-live="polite" style={{ minWidth: 104, textAlign: "center", color: set ? "var(--accent)" : "var(--text-secondary)", fontWeight: set ? 600 : 400 }}>
          {value}
        </span>
        <button type="button" className="icon-button" disabled={!canUp} onClick={() => onStep(1)} aria-label={`${label}: more`}>
          <Plus size={16} aria-hidden="true" />
        </button>
      </div>
    </div>
  );
}

/** Each day the shape rewrote, old sessions struck through above the new, then each reason a rule held a nudge back. */
function WhatChanged({ outcome }: { outcome: Outcome }) {
  const { changes, heldBack } = outcome;
  return (
    <section className="card stack" aria-label="What changed">
      <h2>What changed</h2>
      {changes.length === 0 ? <p className="secondary">Nothing in the next two weeks changed.</p> : null}
      {changes.map((c) => {
        const row = (
          <>
            <span className="mono small" style={{ width: 88, flex: "none" }}>
              {shortWeekday(c.day)} {shortDate(c.day)}
            </span>
            <div className="small grow">
              <div className="secondary" style={{ textDecoration: "line-through" }}>{c.before.join(", ") || "Rest"}</div>
              <div>{c.after.join(", ") || "Rest"}</div>
            </div>
          </>
        );
        return c.sessionId ? (
          <Link key={c.day} to={`/sessions/${encodeURIComponent(c.sessionId)}`} className="row card-link" style={{ alignItems: "flex-start" }}>
            {row}
            <ChevronRight size={16} className="secondary" aria-hidden="true" />
          </Link>
        ) : (
          <div key={c.day} className="row" style={{ alignItems: "flex-start" }}>
            {row}
          </div>
        );
      })}
      {heldBack.length > 0 ? (
        <div className="stack" style={{ gap: 6 }} aria-label="Held back by the plan's rules">
          <h3 className="secondary small">Held back by the plan's rules</h3>
          {heldBack.map((note) => (
            <p key={note} className="small row" style={{ alignItems: "flex-start" }}>
              <ShieldHalf size={16} className="secondary" style={{ flex: "none", marginTop: 2 }} aria-hidden="true" />
              <span>{note}</span>
            </p>
          ))}
        </div>
      ) : null}
    </section>
  );
}
