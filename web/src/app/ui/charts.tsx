// SVG charts drawn from the same series the apps get, coloured by the zone, fatigue and form tokens.
import type { FitnessPoint } from "@zephyr/api";
import { dayOfInstant, shortDate } from "../lib/dates";
import { durationLabel, hours, minutes } from "../lib/format";
import { zoneColor } from "./icons";

const W = 600;

function path(points: [number, number][]): string {
  return points.map(([x, y], i) => `${i === 0 ? "M" : "L"}${x.toFixed(1)},${y.toFixed(1)}`).join(" ");
}

/** Fitness, fatigue and form over the range, with the plan's forecast dashed after today. */
export function FitnessChart({ series, forecast }: { series: FitnessPoint[]; forecast: FitnessPoint[] }) {
  const all = [...series, ...forecast];
  if (all.length < 2) return null;
  const H = 180;
  const values = all.flatMap((p) => [p.fitness, p.fatigue, p.form]);
  const max = Math.max(10, ...values);
  const min = Math.min(0, ...values);
  const x = (i: number) => (i / (all.length - 1)) * W;
  const y = (v: number) => H - 16 - ((v - min) / (max - min)) * (H - 24);
  const line = (key: "fitness" | "fatigue" | "form", from: number, to: number) => path(all.slice(from, to).map((p, i) => [x(from + i), y(p[key])]));
  const last = series.length;
  const ticks = [0, Math.floor(all.length / 2), all.length - 1];
  const latest = series.at(-1);
  return (
    <figure className="stack" style={{ margin: 0 }}>
      <svg
        className="chart"
        viewBox={`0 0 ${W} ${H}`}
        role="img"
        aria-label={latest ? `Fitness ${Math.round(latest.fitness)}, fatigue ${Math.round(latest.fatigue)}, form ${Math.round(latest.form)}` : "Fitness chart"}
      >
        <line className="grid-line" x1={0} x2={W} y1={y(0)} y2={y(0)} />
        <path d={line("form", 0, last)} fill="none" stroke="var(--chart-form)" strokeWidth={1.5} />
        <path d={line("fatigue", 0, last)} fill="none" stroke="var(--chart-fatigue)" strokeWidth={1.5} />
        <path d={line("fitness", 0, last)} fill="none" stroke="var(--accent)" strokeWidth={2.5} />
        {forecast.length > 0 ? (
          <path d={line("fitness", Math.max(0, last - 1), all.length)} fill="none" stroke="var(--accent)" strokeWidth={2} strokeDasharray="5 4" opacity={0.7} />
        ) : null}
        {ticks.map((i) => (
          <text key={i} x={x(i)} y={H - 2} textAnchor={i === 0 ? "start" : i === all.length - 1 ? "end" : "middle"}>
            {shortDate(dayOfInstant(all[i]!.date))}
          </text>
        ))}
      </svg>
      <figcaption className="legend">
        <span style={{ ["--swatch" as string]: "var(--accent)" }}>Fitness</span>
        <span style={{ ["--swatch" as string]: "var(--chart-fatigue)" }}>Fatigue</span>
        <span style={{ ["--swatch" as string]: "var(--chart-form)" }}>Form</span>
        {forecast.length > 0 ? <span style={{ ["--swatch" as string]: "var(--text-secondary)" }}>Forecast dashed</span> : null}
      </figcaption>
    </figure>
  );
}

/** Best power per duration, on a log scale from seconds to hours. */
export function PowerCurveChart({ curve }: { curve: Record<string, number> }) {
  const points = Object.entries(curve)
    .map(([s, w]) => [Number(s), w] as const)
    .filter(([s, w]) => s > 0 && w > 0)
    .sort((a, b) => a[0] - b[0]);
  if (points.length < 2) return null;
  const H = 180;
  const minS = Math.log(points[0]![0]);
  const maxS = Math.log(points.at(-1)![0]);
  const maxW = Math.max(...points.map((p) => p[1]));
  const x = (s: number) => ((Math.log(s) - minS) / (maxS - minS || 1)) * W;
  const y = (w: number) => H - 16 - (w / maxW) * (H - 24);
  const marks = [5, 60, 300, 1200, 3600].filter((s) => s >= points[0]![0] && s <= points.at(-1)![0]);
  const at = (s: number) => points.find((p) => p[0] >= s)?.[1];
  return (
    <svg
      className="chart"
      viewBox={`0 0 ${W} ${H}`}
      role="img"
      aria-label={`Power curve: ${marks.map((s) => `${durationLabel(s)} ${Math.round(at(s) ?? 0)} watts`).join(", ")}`}
    >
      <path d={path(points.map(([s, w]) => [x(s), y(w)]))} fill="none" stroke="var(--accent)" strokeWidth={2.5} />
      {marks.map((s) => (
        <g key={s}>
          <line className="grid-line" x1={x(s)} x2={x(s)} y1={0} y2={H - 14} strokeDasharray="2 4" />
          <text x={x(s)} y={H - 2} textAnchor="middle">
            {durationLabel(s)}
          </text>
          <text x={x(s) + 3} y={y(at(s) ?? 0) - 4}>
            {Math.round(at(s) ?? 0)} W
          </text>
        </g>
      ))}
    </svg>
  );
}

/** Load ridden per week against what was planned. */
export function WeeklyLoadChart({ weeks }: { weeks: { start: string; tss: number; plannedTSS: number }[] }) {
  if (weeks.length === 0) return null;
  const H = 150;
  const max = Math.max(50, ...weeks.flatMap((w) => [w.tss, w.plannedTSS]));
  const band = W / weeks.length;
  const bar = Math.min(28, band * 0.6);
  const y = (v: number) => H - 16 - (v / max) * (H - 24);
  return (
    <svg className="chart" viewBox={`0 0 ${W} ${H}`} role="img" aria-label={`Weekly load over ${weeks.length} weeks`}>
      {weeks.map((w, i) => {
        const cx = band * i + band / 2;
        return (
          <g key={w.start}>
            <rect x={cx - bar / 2} y={y(w.plannedTSS)} width={bar} height={H - 16 - y(w.plannedTSS)} rx={4} fill="var(--subtle-fill)" />
            <rect x={cx - bar / 2} y={y(w.tss)} width={bar} height={H - 16 - y(w.tss)} rx={4} fill="var(--accent)" />
            {weeks.length <= 12 || i % Math.ceil(weeks.length / 8) === 0 ? (
              <text x={cx} y={H - 2} textAnchor="middle">
                {shortDate(w.start)}
              </text>
            ) : null}
          </g>
        );
      })}
    </svg>
  );
}

const ZONE_NAMES = ["Recovery", "Endurance", "Tempo", "Threshold", "VO2max", "Anaerobic", "Neuromuscular"];
export const HEART_RATE_ZONE_NAMES = ["Recovery", "Aerobic", "Tempo", "Threshold", "VO2max"];

/** Seconds per power zone as bars, each with its name and time so colour is never the only signal. */
// A workout's zones run minutes; a season's run hundreds of hours.
const zoneTime = (s: number) => (s < 36_000 ? minutes(s / 60) : hours(s));

export function ZoneBars({ seconds, names = ZONE_NAMES, kind = "Zone" }: { seconds: number[]; names?: string[]; kind?: string }) {
  const total = seconds.reduce((a, b) => a + b, 0);
  if (total === 0) return <p className="secondary small">No power data in this range.</p>;
  return (
    <div className="stack" style={{ gap: 6 }}>
      {seconds.map((s, i) => (
        <div key={i} className="zone-bar" aria-label={`${kind} ${i + 1}, ${names[i]}: ${zoneTime(s)}`}>
          <span className="mono">Z{i + 1}</span>
          <div className="progress-bar" aria-hidden="true">
            <span style={{ width: `${(s / total) * 100}%`, background: zoneColor(i + 1) }} />
          </div>
          <span className="mono secondary" style={{ textAlign: "right" }}>
            {zoneTime(s)}
          </span>
        </div>
      ))}
    </div>
  );
}
