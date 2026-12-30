import type { TodayView } from "@zephyr/api";
import { ChevronRight, Flag, Trophy } from "lucide-react";
import { dayOfInstant, relativeDay } from "../lib/dates";
import { hours, minutes } from "../lib/format";
import { Link } from "../lib/Link";

const FORM_COLORS: Record<string, string> = {
  fresh: "var(--success)",
  neutral: "var(--text-secondary)",
  productive: "var(--chart-form)",
  overreaching: "var(--danger)",
};

export function BlockCard({ block }: { block: NonNullable<TodayView["block"]> }) {
  const day = dayOfInstant(block.date);
  const text = block.kind === "recoveryWeek" ? `Recovery week from ${relativeDay(day)}` : `${block.name}: ${relativeDay(day)}`;
  return (
    <section className="card stack" aria-label="Block">
      <div className="card-title">
        <Flag size={18} className="secondary" aria-hidden="true" />
        <h2>Next in your block</h2>
      </div>
      {block.sessionID ? (
        <Link to={`/sessions/${encodeURIComponent(block.sessionID)}`}>{text}</Link>
      ) : (
        <p>{text}</p>
      )}
    </section>
  );
}

export function WeekCard({ week }: { week: NonNullable<TodayView["week"]> }) {
  const done = week.sessions.filter((s) => s.status === "completed");
  const doneTSS = done.reduce((t, s) => t + s.plannedTSS, 0);
  const share = week.plannedTSS > 0 ? Math.min(1, doneTSS / week.plannedTSS) : 0;
  return (
    <section className="card stack" aria-label="This week">
      <h2>This week</h2>
      <div className="metrics">
        <Metric value={`${done.length} of ${week.sessions.length}`} label="Sessions" />
        <Metric value={`${Math.round(doneTSS)} / ${Math.round(week.plannedTSS)}`} label="TSS" />
        <Metric value={minutes(week.plannedMinutes)} label="Planned" />
      </div>
      <div className="progress-bar" role="progressbar" aria-label="Week's load done" aria-valuemin={0} aria-valuemax={100} aria-valuenow={Math.round(share * 100)}>
        <span style={{ width: `${share * 100}%` }} />
      </div>
    </section>
  );
}

export function FormCard({ form }: { form: NonNullable<TodayView["form"]> }) {
  return (
    <section className="card stack" aria-label="Form">
      <div className="row spread">
        <h2>Form</h2>
        <strong style={{ color: FORM_COLORS[form.state] }}>{form.title}</strong>
      </div>
      <div className="metrics">
        <Metric value={Math.round(form.form).toString()} label="Form" color="var(--chart-form)" />
        <Metric value={Math.round(form.fitness).toString()} label="Fitness" color="var(--accent)" />
        <Metric value={Math.round(form.fatigue).toString()} label="Fatigue" color="var(--chart-fatigue)" />
      </div>
      <p className="secondary small">{form.advice}</p>
    </section>
  );
}

export function LevelCard({ level, streak }: { level: TodayView["level"]; streak: number }) {
  const span = level.nextXP ? level.nextXP - level.startXP : 1;
  const share = level.nextXP ? (level.xp - level.startXP) / span : 1;
  return (
    <Link to="/progress/achievements" className="card card-link stack" aria-label={`Level ${level.number}, achievements`}>
      <div className="row spread">
        <div className="card-title">
          <Trophy size={18} className="secondary" aria-hidden="true" />
          <h2>Level {level.number}</h2>
        </div>
        <ChevronRight size={18} className="secondary" aria-hidden="true" />
      </div>
      <div className="progress-bar" aria-hidden="true">
        <span style={{ width: `${share * 100}%` }} />
      </div>
      <p className="secondary small mono">
        {level.nextXP ? `${Math.round(level.xp - level.startXP)} of ${Math.round(span)} XP to level ${level.number + 1}` : `${Math.round(level.xp)} XP`}
        {streak > 0 ? ` · ${streak}-day streak` : ""}
      </p>
    </Link>
  );
}

export function RecentCard({ recent }: { recent: TodayView["recent"] }) {
  return (
    <section className="stack" aria-label="Recent activities">
      <h2 className="section-title">Recent activities</h2>
      <div className="panel">
        {recent.slice(0, 3).map((a) => (
          <Link key={a.id} to={`/activities/${encodeURIComponent(a.id)}`} className="form-row card-link">
            <span className="grow">
              <strong>{a.name}</strong>
              <div className="secondary small mono">
                {relativeDay(dayOfInstant(a.startDate))} · {hours(a.durationSec)}
                {a.tss ? ` · ${Math.round(a.tss)} TSS` : ""}
              </div>
            </span>
            <ChevronRight size={18} className="secondary" aria-hidden="true" />
          </Link>
        ))}
        <Link to="/activities" className="form-row card-link">
          <span>All activities</span>
          <ChevronRight size={18} className="secondary" aria-hidden="true" />
        </Link>
      </div>
    </section>
  );
}

export function Metric({ value, label, color, big }: { value: string; label: string; color?: string; big?: boolean }) {
  return (
    <div className="metric">
      <span className={big ? "metric-value big" : "metric-value"} style={color ? { color } : undefined}>
        {value}
      </span>
      <span className="metric-label">{label}</span>
    </div>
  );
}
