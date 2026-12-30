import { useState } from "react";
import type { TodayView } from "@zephyr/api";
import { Gauge, HeartPulse, Loader2, Plane, Thermometer } from "lucide-react";
import { api, failureText } from "../lib/api";
import { dayOfInstant } from "../lib/dates";
import { usePlan } from "../stores/plan";
import { field, useProfile } from "../stores/profile";
import { toast } from "../stores/toast";
import { useToday } from "../stores/views";
import { Menu } from "./Menu";

const FEELINGS = ["Awful", "Tired", "OK", "Good", "Great"];
const SORENESS = ["Not sore", "A little", "Sore", "Very sore"];
const LEVEL_COLORS = { ready: "var(--success)", steady: "var(--warning)", recover: "var(--danger)" };
const BREAK_ICONS = { sick: Thermometer, injured: HeartPulse, travelling: Plane };
const BREAK_WORDS = { sick: "sick", injured: "injured", travelling: "travelling" };

interface PlanBreak {
  reason: keyof typeof BREAK_ICONS;
  start: string;
  end?: string;
}

/** The score ring, its reasons, the morning check-in and Can't train, as the apps' readiness card. */
export function ReadinessCard({ today }: { today: TodayView }) {
  const r = today.readiness;
  const profile = useProfile((s) => s.profile);
  const run = usePlan((s) => s.run);
  const busy = usePlan((s) => s.busy);
  const [sending, setSending] = useState(false);
  const breaks = field<PlanBreak[]>(profile, "breaks", []);
  const ongoing = [...breaks].reverse().find((b) => b.end === undefined);

  const checkIn = async (answers: { feeling?: number; soreness?: number }) => {
    setSending(true);
    try {
      const res = await api<{ changed: string[] }>("/checkins", { method: "POST", body: { date: today.date, answers } });
      await useToday.getState().load({ silent: true });
      if (res.changed.length > 0) {
        toast("Your plan changed to match how you feel.", "success");
        void usePlan.getState().load({ silent: true });
      }
    } catch (err) {
      toast(failureText(err), "danger");
    } finally {
      setSending(false);
    }
  };

  const cantTrain = (
    <Menu
      label="Can't train? Sick, injured or away"
      trigger={<span className="small">Can't train?</span>}
      className="cant-train"
      groups={[
        {
          heading: "Can't train? Sick, injured or away",
          entries: (["sick", "injured", "travelling"] as const).map((reason) => ({
            label: reason === "travelling" ? "Travelling" : reason[0]!.toUpperCase() + reason.slice(1),
            onSelect: () => void run({ kind: "break", reason }),
          })),
        },
      ]}
    />
  );

  if (ongoing) {
    const Icon = BREAK_ICONS[ongoing.reason];
    const startDay = dayOfInstant(ongoing.start);
    const days = Math.round((Date.parse(`${today.date}T12:00:00`) - Date.parse(`${startDay}T12:00:00`)) / 86_400_000) + 1;
    return (
      <section className="card stack" aria-label="Readiness">
        <div className="card-title">
          <Icon size={22} className="secondary" aria-hidden="true" />
          <h2>Plan paused: you're {BREAK_WORDS[ongoing.reason]}</h2>
        </div>
        <p className="secondary">{days <= 1 ? "From today. Rest up." : `Day ${days}. Readiness leaves these days out of your normal.`}</p>
        <p className="secondary small">{days <= 1 ? "Changed your mind?" : "Feeling better?"}</p>
        <div>
          <button type="button" className="button button-secondary" disabled={busy !== null} onClick={() => void run({ kind: "endBreak" })}>
            {busy === "plan" ? <Loader2 size={16} className="spin" aria-hidden="true" /> : null}
            {days <= 1 ? "I can train today" : "I'm better, ease me back in"}
          </button>
        </div>
      </section>
    );
  }

  if (!r) {
    return (
      <section className="card stack" aria-label="Readiness">
        <div className="row spread">
          <div className="card-title">
            <Gauge size={22} className="secondary" aria-hidden="true" />
            <h2>Readiness</h2>
          </div>
          {cantTrain}
        </div>
        <p className="secondary">Two weeks of rides and Zephyr can tell how ready you are each day.</p>
      </section>
    );
  }

  const color = LEVEL_COLORS[r.level];
  const sources = ["your training load", ...(r.feeling ? ["how you feel"] : []), ...(r.health.length > 0 ? ["Health"] : [])];
  const caption = `From ${sources.length > 1 ? `${sources.slice(0, -1).join(", ")} and ${sources.at(-1)}` : sources[0]}`;
  return (
    <section className="card stack" aria-label="Readiness">
      <div className="row">
        <Ring score={r.score} color={color} />
        <div className="grow stack" style={{ gap: 4 }}>
          <h2>{r.headline}</h2>
          <p className="secondary small">{r.advice}</p>
          <p className="secondary tiny">{caption}</p>
        </div>
        {cantTrain}
      </div>
      <ul className="chips wrap-chips" aria-label="Reasons">
        {r.factors.map((f) => (
          <li key={f.title} className="chip static">
            {f.title} <span className="secondary">{f.detail}</span>{" "}
            <strong className="mono" style={{ color: f.points > 0 ? "var(--success)" : f.points < 0 ? "var(--danger)" : undefined }}>
              {f.points > 0 ? `+${Math.round(f.points)}` : f.points < 0 ? `−${Math.abs(Math.round(f.points))}` : "0"}
            </strong>
          </li>
        ))}
      </ul>
      <fieldset className="checkin" disabled={sending}>
        <legend>How do you feel?</legend>
        <div className="chips">
          {FEELINGS.map((title, i) => (
            <button key={title} type="button" className="chip" aria-pressed={r.feeling === i + 1} onClick={() => void checkIn({ feeling: i + 1, soreness: r.soreness })}>
              {title}
            </button>
          ))}
        </div>
      </fieldset>
      {r.feeling ? (
        <fieldset className="checkin" disabled={sending}>
          <legend>How sore are you?</legend>
          <div className="chips">
            {SORENESS.map((title, i) => (
              <button key={title} type="button" className="chip" aria-pressed={r.soreness === i + 1} onClick={() => void checkIn({ feeling: r.feeling, soreness: i + 1 })}>
                {title}
              </button>
            ))}
          </div>
        </fieldset>
      ) : null}
    </section>
  );
}

function Ring({ score, color }: { score: number; color: string }) {
  const c = 2 * Math.PI * 26;
  return (
    <svg width="64" height="64" viewBox="0 0 64 64" role="img" aria-label={`Readiness ${Math.round(score)} of 100`} style={{ flex: "none" }}>
      <circle cx="32" cy="32" r="26" fill="none" stroke="var(--subtle-fill)" strokeWidth="6" />
      <circle cx="32" cy="32" r="26" fill="none" stroke={color} strokeWidth="6" strokeLinecap="round" strokeDasharray={`${(score / 100) * c} ${c}`} transform="rotate(-90 32 32)" />
      <text x="32" y="37" textAnchor="middle" fontSize="16" fontWeight="600" fill="var(--text-primary)">
        {Math.round(score)}
      </text>
    </svg>
  );
}
