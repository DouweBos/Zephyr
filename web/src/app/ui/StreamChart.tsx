// One chart per stream of an activity (power, heart rate, cadence, speed, elevation), averaged to a few hundred points
// by the engine's ActivitySeries, each with its average and highest, as the apps' activity detail shows them.
import type { ActivityStreams } from "@zephyr/engine/src/core/models";
import { SERIES_INFO, seriesKinds, seriesPoints, seriesSummary, type SeriesKind } from "../lib/engine";
import { clock } from "../lib/format";

const W = 600;
const H = 120;

const COLORS: Record<SeriesKind, string> = {
  power: "var(--accent)",
  heartRate: "var(--danger)",
  cadence: "var(--info)",
  speed: "var(--success)",
  elevation: "var(--text-secondary)",
};

const fmt = (kind: SeriesKind, v: number) => (kind === "speed" ? v.toFixed(1) : String(Math.round(v)));

export function StreamCharts({ streams }: { streams: ActivityStreams | undefined }) {
  const kinds = seriesKinds(streams);
  if (!streams || kinds.length === 0) return null;
  return (
    <>
      {kinds.map((k) => (
        <StreamChart key={k} kind={k} streams={streams} />
      ))}
    </>
  );
}

function StreamChart({ kind, streams }: { kind: SeriesKind; streams: ActivityStreams }) {
  const points = seriesPoints(kind, streams);
  const summary = seriesSummary(kind, streams);
  if (points.length < 2 || !summary) return null;
  const { title, unit } = SERIES_INFO[kind];
  const first = points[0]!.second;
  const span = Math.max(1, points.at(-1)!.second - first);
  const values = points.map((p) => p.value);
  // Elevation reads against its own range; the others from zero.
  const min = kind === "elevation" ? Math.min(...values) : 0;
  const max = Math.max(min + 1, ...values);
  const x = (s: number) => ((s - first) / span) * W;
  const y = (v: number) => H - 4 - ((v - min) / (max - min)) * (H - 12);
  const line = points.map((p, i) => `${i === 0 ? "M" : "L"}${x(p.second).toFixed(1)},${y(p.value).toFixed(1)}`).join(" ");
  const area = `${line} L${W},${H} L0,${H} Z`;
  const color = COLORS[kind];
  return (
    <section className="card stack" aria-label={title}>
      <div className="row spread wrap">
        <h2>{title}</h2>
        <span className="secondary small mono">
          avg {fmt(kind, summary.average)} · max {fmt(kind, summary.max)} {unit}
        </span>
      </div>
      <svg
        className="chart"
        viewBox={`0 0 ${W} ${H + 14}`}
        role="img"
        aria-label={`${title}: average ${fmt(kind, summary.average)} ${unit}, highest ${fmt(kind, summary.max)} ${unit}`}
      >
        <path d={area} fill={color} opacity={0.12} />
        <path d={line} fill="none" stroke={color} strokeWidth={1.5} />
        <text x={0} y={H + 12} textAnchor="start">
          0:00
        </text>
        <text x={W} y={H + 12} textAnchor="end">
          {clock(span)}
        </text>
      </svg>
    </section>
  );
}
