import { useEffect } from "react";
import type { ActivityBrief } from "@zephyr/api";
import { Bike, ChevronRight } from "lucide-react";
import { dayOfInstant, relativeDay } from "../lib/dates";
import { hours, km } from "../lib/format";
import { Link } from "../lib/Link";
import { Empty, Failure, Page, Skeleton } from "../shell/states";
import { useActivities } from "../stores/views";

export function Activities() {
  const { data, error, load } = useActivities();
  useEffect(() => {
    void load();
  }, [load]);
  if (!data) return <Page title="Activities">{error ? <Failure message={error} retry={() => void load()} /> : <Skeleton height={64} count={6} />}</Page>;
  const list = data.activities;
  return (
    <Page title="Activities">
      {list.length === 0 ? (
        <Empty icon={<Bike size={28} className="secondary" aria-hidden="true" />} title="No rides yet" />
      ) : (
        <div className="panel">
          {list.map((a) => (
            <Link key={a.id} to={`/activities/${encodeURIComponent(a.id)}`} className="form-row card-link">
              <span className="grow">
                <strong>{a.name}</strong>
                <div className="secondary small mono">
                  {relativeDay(dayOfInstant(a.startDate))} · {hours(a.durationSec)}
                  {a.distanceM ? ` · ${km(a.distanceM)}` : ""}
                  {a.tss ? ` · ${Math.round(a.tss)} TSS` : ""}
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
