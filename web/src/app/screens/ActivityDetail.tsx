import { useEffect, useState } from "react";
import type { ActivityDetail as Detail } from "@zephyr/api";
import { ChevronRight } from "lucide-react";
import { api, failureText } from "../lib/api";
import { dayOfInstant, longDate } from "../lib/dates";
import { clock, km } from "../lib/format";
import { Link } from "../lib/Link";
import { useRoute } from "../lib/router";
import { Failure, Page, Skeleton } from "../shell/states";
import { afterReplan } from "../stores/plan";
import { toast } from "../stores/toast";
import { ActivityLaps, ActivityZones, stravaUrl } from "../ui/ActivityExtras";
import { HowItWent } from "../ui/HowItWent";
import { RouteMap } from "../ui/RouteMap";
import { StreamCharts } from "../ui/StreamChart";
import { StrengthSets } from "../ui/StrengthSets";
import { Metric } from "../ui/TodayCards";

const SOURCES: Record<string, string> = { zephyr: "Zephyr", strava: "Strava", garmin: "Garmin", zwift: "Zwift", intervals: "intervals.icu" };

/** One activity: its numbers, the effort rating, how its session went, its route and a chart per stream. */
export function ActivityDetail() {
  const { params } = useRoute();
  const [activity, setActivity] = useState<Detail | null>(null);
  const [error, setError] = useState<string | null>(null);
  const fetchIt = () => {
    setError(null);
    api<Detail>(`/activities/${encodeURIComponent(params.id!)}`)
      .then(setActivity)
      .catch((err) => setError(failureText(err)));
  };
  useEffect(fetchIt, [params.id]);
  const a = activity;
  if (!a) return <Page title="Activity">{error ? <Failure message={error} retry={fetchIt} /> : <Skeleton count={3} />}</Page>;
  const strength = a.sport === "strength";
  const strava = stravaUrl(a);
  return (
    <Page title={a.name} subtitle={`${longDate(dayOfInstant(a.startDate))} · ${SOURCES[a.source] ?? a.source}`}>
      <section className="card">
        <div className="metrics">
          <Metric value={clock(a.durationSec)} label="Time" />
          {a.distanceM ? <Metric value={km(a.distanceM)} label="Distance" /> : null}
          {a.elevationM ? <Metric value={`${Math.round(a.elevationM)} m`} label="Climbing" /> : null}
          {a.tss ? <Metric value={String(Math.round(a.tss))} label="TSS" /> : null}
          {a.normalizedPower ? <Metric value={`${Math.round(a.normalizedPower)} W`} label="NP" /> : null}
          {a.avgPower ? <Metric value={`${Math.round(a.avgPower)} W`} label="Average power" /> : null}
          {a.avgHeartRate ? <Metric value={`${Math.round(a.avgHeartRate)} bpm`} label="Heart rate" /> : null}
          {a.avgCadence ? <Metric value={`${Math.round(a.avgCadence)} rpm`} label="Cadence" /> : null}
        </div>
        {strava ? (
          <a href={strava} target="_blank" rel="noopener noreferrer" className="strava-link">
            View on Strava
          </a>
        ) : null}
      </section>
      <Effort activity={a} onRated={setActivity} />
      {a.strength ? <StrengthSets log={a.strength} /> : null}
      {a.review ? (
        <>
          <Link to={`/sessions/${encodeURIComponent(a.review.sessionId)}`} className="card row card-link">
            <span className="grow">The planned session it completed</span>
            <ChevronRight size={18} className="secondary" aria-hidden="true" />
          </Link>
          {strength ? null : <HowItWent review={a.review} />}
        </>
      ) : null}
      <RouteMap track={a.track} />
      <StreamCharts streams={a.streams} />
      {strength ? null : <ActivityZones zones={a.zones} />}
      <ActivityLaps laps={a.laps} />
    </Page>
  );
}

/** "How hard was it?": session RPE 1–10, which the backend uses to score strength and calibrate rides, then replans. */
function Effort({ activity, onRated }: { activity: Detail; onRated: (a: Detail) => void }) {
  const [busy, setBusy] = useState(false);
  const current = activity.strength?.sessionRPE ?? activity.sessionRPE;
  const rate = async (rpe: number) => {
    setBusy(true);
    try {
      const answer = await api<{ messages: string[]; activity?: Partial<Detail> }>(`/activities/${encodeURIComponent(activity.id)}`, {
        method: "PATCH",
        body: { sessionRPE: rpe },
      });
      onRated({ ...activity, ...answer.activity, review: activity.review, track: activity.track, streams: activity.streams });
      toast("Effort saved.", "success");
      await afterReplan(answer.messages);
    } catch (err) {
      toast(failureText(err), "danger");
    } finally {
      setBusy(false);
    }
  };
  return (
    <section className="card stack" aria-label="How hard was it?">
      <div className="row spread wrap">
        <h2>How hard was it?</h2>
        <span className="secondary small">1 very easy · 10 all out</span>
      </div>
      <div className="segmented rpe" role="group" aria-label="Effort, 1 to 10">
        {Array.from({ length: 10 }, (_, i) => i + 1).map((n) => (
          <button key={n} type="button" aria-pressed={current === n} aria-label={`Effort ${n} of 10`} disabled={busy} onClick={() => void rate(n)}>
            <span className="mono">{n}</span>
          </button>
        ))}
      </div>
    </section>
  );
}
