// The ride's HUD over the world: the numbers, the workout card, the pacer's group line and the elevation profile, in glass.
import { Users, Zap } from "lucide-react";
import { powerZone } from "../lib/engine";
import { clock, km } from "../lib/format";
import { zoneColor } from "../ui/icons";
import type { HostStatus, HudNumbers } from "./driver";
import { RouteProfile } from "./RouteProfile";

const reading = (v: number | undefined, digits = 0) => (v === undefined || Number.isNaN(v) ? "–" : v.toFixed(digits));

function Number_({ value, unit, label, color, hero }: { value: string; unit: string; label: string; color?: string; hero?: boolean }) {
  return (
    <div className={hero ? "hud-number hero" : "hud-number"} aria-label={`${label} ${value} ${unit}`}>
      <span className="value" style={color ? { color } : undefined}>
        {value}
        <span className="unit">{unit}</span>
      </span>
      <span className="label">{label}</span>
    </div>
  );
}

export function RideHud({ numbers, status, ftp, profile, routeName }: { numbers: HudNumbers | null; status: HostStatus; ftp: number; profile: number[]; routeName: string }) {
  const n = numbers;
  const power = n?.power;
  const zone = power !== undefined && !Number.isNaN(power) && ftp > 0 ? powerZone(power / ftp).index : null;
  return (
    <>
      <section className="hud-panel hud-numbers" aria-label="Ride numbers">
        <Number_ value={reading(power)} unit="W" label="Power" color={zone ? zoneColor(zone) : undefined} hero />
        <Number_ value={reading(n?.heartRate)} unit="bpm" label="Heart rate" />
        <Number_ value={reading(n?.cadence)} unit="rpm" label="Cadence" />
        <Number_ value={reading(n?.speed, 1)} unit="km/h" label="Speed" />
      </section>
      <section className="hud-panel hud-totals" aria-label="Ride totals">
        <Number_ value={n ? km(n.distance).replace(" km", "") : "–"} unit="km" label="Distance" />
        <Number_ value={reading(n?.climbed)} unit="m" label="Climbed" />
        <Number_ value={clock(n?.seconds ?? 0)} unit="" label="Time" />
      </section>
      <div className="hud-bottom">
        {status.player ? <WorkoutCard status={status} ftp={ftp} /> : null}
        {status.pacerGroup || status.ridingOnAeolia ? <GroupCard status={status} /> : null}
        <section className="hud-panel hud-profile" aria-label="Elevation">
          <div className="row spread small">
            <span>{routeName}</span>
            <span className="mono">
              {reading(n?.elevation)} m · {n && !Number.isNaN(n.grade) ? `${(n.grade * 100).toFixed(1)}%` : "–"}
            </span>
          </div>
          <RouteProfile heights={profile} at={n && n.routeLength > 0 ? n.routeM / n.routeLength : undefined} height={56} label="Elevation profile of the route, with where you are" />
        </section>
      </div>
    </>
  );
}

function WorkoutCard({ status, ftp }: { status: HostStatus; ftp: number }) {
  const p = status.player!;
  const index = p.currentIndex;
  const step = index === null ? null : p.intervals[index];
  const zoneOf = (w: number | null) => (w && ftp > 0 ? zoneColor(powerZone(w / ftp).index) : undefined);
  const name = status.workoutPart?.name;
  if (p.isFinished) {
    return (
      <section className="hud-panel hud-workout" aria-label="Workout">
        <strong>Workout done: riding on.</strong>
        <span className="secondary small">End the ride when you're ready.</span>
      </section>
    );
  }
  return (
    <section className="hud-panel hud-workout" aria-label="Workout">
      <div className="row spread small">
        <span>
          {name ? `${name} · ` : ""}
          {step ? `${stepTitle(step.kind)} ${index! + 1} of ${p.intervals.length}` : "Starting"}
        </span>
        {status.isErg ? (
          <span className="erg-badge">
            <Zap size={12} aria-hidden="true" /> ERG
          </span>
        ) : null}
      </div>
      <div className="row spread">
        <span className="hud-target" style={{ color: zoneOf(p.targetWatts) }} aria-label={`Target ${p.targetWatts ?? "free"} watts`}>
          {p.targetWatts !== null ? `${Math.round(p.targetWatts)} W` : "Free"}
          {step?.cadence ? <span className="unit"> at {step.cadence} rpm</span> : null}
        </span>
        <span className="hud-countdown mono" aria-label="Interval time left">
          {clock(p.timeLeftInInterval)}
        </span>
      </div>
      <div className="row spread small secondary">
        <span>
          Next: <span style={{ color: zoneOf(p.nextTargetWatts) }}>{p.nextTargetWatts !== null ? `${Math.round(p.nextTargetWatts)} W` : "the end"}</span>
          {status.intervalAverage ? ` · Average ${Math.round(status.intervalAverage)} W` : ""}
        </span>
        <span className="mono">{clock(p.timeLeft)} left</span>
      </div>
    </section>
  );
}

/** The pacer's group you're in or nearest, and how many ride the island. */
function GroupCard({ status }: { status: HostStatus }) {
  const g = status.pacerGroup;
  const gap = g ? Math.round(Math.abs(g.gapSeconds)) : 0;
  return (
    <section className="hud-panel hud-group" aria-label="Group">
      {g ? (
        <div className="row small">
          <Users size={14} aria-hidden="true" />
          <span>
            {g.isIn ? <strong>In {g.name}'s group</strong> : `${g.name} ${gap} s ${g.gapSeconds >= 0 ? "ahead" : "behind"}`}
            <span className="secondary mono"> · {g.wattsPerKg.toFixed(1)} W/kg</span>
          </span>
        </div>
      ) : null}
      {status.ridingOnAeolia ? <span className="secondary small">{status.ridingOnAeolia} riding on Aeolia</span> : null}
    </section>
  );
}

const STEP_TITLES: Record<string, string> = { warmup: "Warm-up", steady: "Steady", interval: "Interval", recovery: "Recovery", cooldown: "Cool-down", ramp: "Ramp" };
const stepTitle = (kind: string) => STEP_TITLES[kind] ?? "Step";
