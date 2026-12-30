import { useEffect } from "react";
import type { ProgressRange, ProgressView } from "@zephyr/api";
import { Bike, ChevronRight, Link2, TrendingUp } from "lucide-react";
import { dayOfInstant, shortDate } from "../lib/dates";
import { DIMENSION_INFO, PROFILE_CONFIDENCE_TITLES, RIDER_TYPE_INFO } from "../lib/engine";
import { durationLabel, hours, km } from "../lib/format";
import { Link } from "../lib/Link";
import { navigate } from "../lib/router";
import { Empty, Failure, Page, Skeleton } from "../shell/states";
import { useProgress, useToday } from "../stores/views";
import { FitnessChart, PowerCurveChart, WeeklyLoadChart, ZoneBars } from "../ui/charts";
import { Segmented } from "../ui/fields";
import { LevelCard, Metric } from "../ui/TodayCards";

const RANGES: { value: ProgressRange; title: string }[] = [
  { value: "4w", title: "4 weeks" },
  { value: "12w", title: "12 weeks" },
  { value: "1y", title: "Year" },
  { value: "all", title: "All" },
];

export function Progress() {
  const { data, error, loading, load, range, setRange } = useProgress();
  const today = useToday((s) => s.data);
  useEffect(() => {
    if (!data) void load();
    if (!useToday.getState().data) void useToday.getState().load({ silent: true });
  }, [data, load]);

  const picker = <Segmented label="Range" value={range} options={RANGES} onChange={setRange} />;
  if (!data || (loading && data.range !== range)) {
    return <Page title="Progress" actions={picker}>{error ? <Failure message={error} retry={() => void load()} /> : <Skeleton height={200} count={4} />}</Page>;
  }
  if (data.totals.activities === 0 && data.fitness.every((p) => p.tss === 0)) {
    return (
      <Page title="Progress" actions={picker}>
        {today ? <LevelCard level={today.level} streak={today.streak} /> : null}
        <Empty icon={<Bike size={28} className="secondary" aria-hidden="true" />} title="No rides yet">
          <p className="secondary">Ride with Zephyr on your Mac or iPhone, or connect a service, and your fitness shows here.</p>
          <button type="button" className="button button-secondary" onClick={() => navigate("/connections")}>
            <Link2 size={16} aria-hidden="true" /> Connect a service
          </button>
        </Empty>
      </Page>
    );
  }
  return (
    <Page title="Progress" actions={picker}>
      {today ? <LevelCard level={today.level} streak={today.streak} /> : null}
      <section className="card stack">
        <h2>Fitness</h2>
        <FitnessChart series={data.fitness} forecast={data.forecast} />
      </section>
      <FtpCard data={data} />
      <section className="card stack">
        <h2>Power curve</h2>
        <PowerCurveChart curve={data.powerCurve} />
      </section>
      <RiderProfileCard profile={data.riderProfile} />
      <section className="card stack">
        <h2>Weekly load</h2>
        <WeeklyLoadChart weeks={data.weeklyLoad} />
        <div className="legend">
          <span style={{ ["--swatch" as string]: "var(--accent)" }}>Ridden</span>
          <span style={{ ["--swatch" as string]: "var(--subtle-fill)" }}>Planned</span>
        </div>
      </section>
      <section className="card stack">
        <h2>Totals</h2>
        <div className="metrics">
          <Metric value={String(data.totals.activities)} label="Activities" />
          <Metric value={hours(data.totals.seconds)} label="Time" />
          <Metric value={km(data.totals.distanceM)} label="Distance" />
          <Metric value={`${Math.round(data.totals.elevationM)} m`} label="Climbing" />
          <Metric value={String(Math.round(data.totals.tss))} label="TSS" />
        </div>
      </section>
      <section className="card stack">
        <h2>Time in zones</h2>
        <ZoneBars seconds={[1, 2, 3, 4, 5, 6, 7].map((z) => data.zones[String(z)] ?? 0)} />
      </section>
      {data.bests.length > 0 ? (
        <section className="card stack">
          <h2>New bests</h2>
          <ul className="steps">
            {data.bests.map((b) => (
              <li key={b.seconds} style={{ gridTemplateColumns: "1fr auto auto" }}>
                <span>{durationLabel(b.seconds)}</span>
                <strong className="mono">{Math.round(b.watts)} W</strong>
                <span className="mono secondary">{b.previous > 0 ? `was ${Math.round(b.previous)} W` : "first"}</span>
              </li>
            ))}
          </ul>
        </section>
      ) : null}
      <Link to="/activities" className="card card-link row spread">
        <span>All activities</span>
        <ChevronRight size={18} className="secondary" aria-hidden="true" />
      </Link>
    </Page>
  );
}

function FtpCard({ data }: { data: ProgressView }) {
  const p = data.prediction;
  return (
    <section className="card stack">
      <div className="card-title">
        <TrendingUp size={18} className="secondary" aria-hidden="true" />
        <h2>FTP</h2>
      </div>
      <div className="metrics">
        <Metric value={`${Math.round(data.ftp)} W`} label="Training with" big />
        {data.estimate.eFTP > 0 ? <Metric value={`${Math.round(data.estimate.eFTP)} W`} label="eFTP from your rides" /> : null}
        {p ? <Metric value={`${Math.round(p.low)}–${Math.round(p.high)} W`} label={`Predicted by ${shortDate(dayOfInstant(p.date))}`} /> : null}
      </div>
      {p ? <p className="secondary small">{p.basis === "yourTrend" ? "From your own trend so far." : "From how riders typically respond to this plan."}</p> : null}
    </section>
  );
}

function RiderProfileCard({ profile }: { profile: ProgressView["riderProfile"] }) {
  const type = profile.type ? RIDER_TYPE_INFO[profile.type] : undefined;
  return (
    <section className="card stack">
      <h2>Rider profile</h2>
      {type ? (
        <div>
          <strong>{type.title}</strong>
          {profile.confidence !== undefined ? <span className="secondary small"> · {PROFILE_CONFIDENCE_TITLES[profile.confidence]}</span> : null}
          <p className="secondary small">{type.explanation}</p>
        </div>
      ) : null}
      {profile.scores.map((s) => {
        const score = Math.round(Math.min(100, Math.max(0, s.rawScore)));
        return (
          <div key={s.dimension} className="zone-bar" style={{ gridTemplateColumns: "88px 1fr 96px" }} aria-label={`${DIMENSION_INFO[s.dimension].title}: ${score} of 100, ${s.wattsPerKg.toFixed(1)} watts per kilo`}>
            <span className="small">{DIMENSION_INFO[s.dimension].title}</span>
            <div className="progress-bar" aria-hidden="true">
              <span style={{ width: `${score}%` }} />
            </div>
            <span className="mono secondary small" style={{ textAlign: "right" }}>
              {s.wattsPerKg.toFixed(1)} W/kg
            </span>
          </div>
        );
      })}
      {profile.missing.length > 0 ? (
        <p className="secondary small">To complete it, ride {profile.missing.map((d) => DIMENSION_INFO[d].effortToComplete).join(", ")}.</p>
      ) : null}
    </section>
  );
}
