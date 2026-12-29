import { useEffect, useState } from "react";
import type { Activity } from "@zephyr/api";
import { Bike, ChevronRight } from "lucide-react";
import { api, failureText } from "../lib/api";
import { dayOfInstant, longDate, relativeDay } from "../lib/dates";
import { clock, hours, km } from "../lib/format";
import { Link } from "../lib/Link";
import { useRoute } from "../lib/router";
import { Empty, Failure, Page, Skeleton } from "../shell/states";
import { useActivities } from "../stores/views";
import { Metric } from "../ui/TodayCards";

export function Activities() {
  const { data, error, load } = useActivities();
  useEffect(() => {
    void load();
  }, [load]);
  if (!data) return <Page title="Activities">{error ? <Failure message={error} retry={() => void load()} /> : <Skeleton height={64} count={6} />}</Page>;
  const list = data.activities.filter((a) => a.summary);
  return (
    <Page title="Activities">
      {list.length === 0 ? (
        <Empty icon={<Bike size={28} className="secondary" aria-hidden="true" />} title="No rides yet" />
      ) : (
        <div className="panel">
          {list.map(({ id, summary: a }) => (
            <Link key={id} to={`/activities/${encodeURIComponent(id)}`} className="form-row card-link">
              <span className="grow">
                <strong>{a!.name}</strong>
                <div className="secondary small mono">
                  {relativeDay(dayOfInstant(a!.startDate))} · {hours(a!.durationSec)}
                  {a!.distanceM ? ` · ${km(a!.distanceM)}` : ""}
                  {a!.tss ? ` · ${Math.round(a!.tss)} TSS` : ""}
                </div>
              </span>
              <ChevronRight size={18} className="secondary" aria-hidden="true" />
            </Link>
          ))}
        </div>
      )}
    </Page>
  );
}

export function ActivityDetail() {
  const { params } = useRoute();
  const [activity, setActivity] = useState<Activity["summary"] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const fetchIt = () => {
    setError(null);
    api<Activity>(`/activities/${encodeURIComponent(params.id!)}`)
      .then((a) => setActivity(a.summary))
      .catch((err) => setError(failureText(err)));
  };
  useEffect(fetchIt, [params.id]);
  const a = activity as { name: string; startDate: string; durationSec: number; distanceM?: number; elevationM?: number; tss?: number; normalizedPower?: number; avgPower?: number; avgHeartRate?: number; avgCadence?: number } | null;
  if (!a) return <Page title="Activity">{error ? <Failure message={error} retry={fetchIt} /> : <Skeleton count={2} />}</Page>;
  return (
    <Page title={a.name} subtitle={longDate(dayOfInstant(a.startDate))}>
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
      </section>
    </Page>
  );
}
