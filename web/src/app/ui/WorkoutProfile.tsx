import type { ServedStep as WorkoutStep } from "../lib/library";
import { clock } from "../lib/format";
import { zoneColor } from "./icons";

const H = 120;
const runsBetween = (s: WorkoutStep) => s.kind === "warmup" || s.kind === "cooldown" || s.kind === "ramp";

/** The workout's power over time, each block coloured by the zone the backend gave it, as the apps draw it. */
export function WorkoutProfile({ steps, ftp, height = H }: { steps: WorkoutStep[]; ftp?: number; height?: number }) {
  const total = steps.reduce((t, s) => t + s.durationSec, 0);
  if (total === 0) return null;
  const peak = Math.max(1.2, ...steps.map((s) => (s.allOut ? 1.6 : Math.max(s.powerLow, s.powerHigh))));
  const W = 600;
  const y = (f: number) => height - (Math.min(f, peak) / peak) * (height - 4);
  let x = 0;
  const shapes = steps.map((s, i) => {
    const w = (s.durationSec / total) * W;
    const low = s.allOut ? 1.6 : s.powerLow;
    const high = s.allOut ? 1.6 : runsBetween(s) ? s.powerHigh : s.powerLow;
    const fill = zoneColor(s.zone);
    const points = `${x},${height} ${x},${y(low)} ${x + w},${y(high)} ${x + w},${height}`;
    x += w;
    return <polygon key={i} points={points} fill={fill} opacity={s.freeRide ? 0.35 : 0.9} />;
  });
  const label = `Workout profile, ${clock(total)}${ftp ? `, peaking at ${Math.round(peak * ftp)} watts` : ""}`;
  return (
    <svg className="chart" viewBox={`0 0 ${W} ${height}`} preserveAspectRatio="none" role="img" aria-label={label} style={{ height }}>
      <line className="grid-line" x1={0} x2={W} y1={y(1)} y2={y(1)} strokeDasharray="4 4" />
      {shapes}
    </svg>
  );
}

/** The step list: time and the target, in watts when the rider's FTP is known. */
export function StepList({ steps, ftp }: { steps: WorkoutStep[]; ftp?: number }) {
  const targetText = (s: WorkoutStep) => {
    if (s.allOut) return "All out";
    if (s.freeRide) return "Free ride";
    const lo = ftp ? Math.round(s.powerLow * ftp) : Math.round(s.powerLow * 100);
    const hi = ftp ? Math.round(s.powerHigh * ftp) : Math.round(s.powerHigh * 100);
    const unit = ftp ? " W" : "%";
    const value = lo === hi ? `${lo}${unit}` : `${lo}–${hi}${unit}`;
    return s.maxSustainable ? `Max sustainable (~${value})` : value;
  };
  return (
    <ol className="steps" aria-label="Steps">
      {steps.map((s, i) => (
        <li key={i}>
          <span className="dot" style={{ background: zoneColor(s.zone) }} aria-hidden="true" />
          <span>{STEP_TITLES[s.kind] ?? s.kind}</span>
          <span className="mono secondary">{clock(s.durationSec)}</span>
          <span className="mono">{targetText(s)}</span>
        </li>
      ))}
    </ol>
  );
}

const STEP_TITLES: Record<string, string> = {
  warmup: "Warm-up",
  steady: "Steady",
  interval: "Interval",
  recovery: "Recovery",
  cooldown: "Cool-down",
  ramp: "Ramp",
};
