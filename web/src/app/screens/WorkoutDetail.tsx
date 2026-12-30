import { useEffect, useState } from "react";
import { Bike, Laptop } from "lucide-react";
import { Link } from "../lib/Link";
import { useSession } from "../auth/session";
import { CATEGORY_TITLES } from "../lib/engine";
import { minutes } from "../lib/format";
import { useRoute } from "../lib/router";
import { Empty, Failure, Page, Skeleton } from "../shell/states";
import { useCatalog } from "../stores/catalog";
import { useToday } from "../stores/views";
import { ZoneBars } from "../ui/charts";
import { Segmented } from "../ui/fields";
import { Metric } from "../ui/TodayCards";
import { StepList, WorkoutProfile } from "../ui/WorkoutProfile";

/** A catalog workout: its lengths, profile and steps, in your watts once signed in. */
export function WorkoutDetail() {
  const { params } = useRoute();
  const { library, error, load } = useCatalog();
  const signedIn = useSession((s) => s.status === "signedIn");
  const ftp = useToday((s) => s.data?.ftp);
  const [id, setId] = useState(params.workoutId!);
  useEffect(() => {
    if (signedIn && !useToday.getState().data) void useToday.getState().load({ silent: true });
  }, [signedIn]);
  if (!library) return <Page title="Workout">{error ? <Failure message="Workouts need a connection." retry={() => void load()} /> : <Skeleton count={2} />}</Page>;
  const template = library.template(id);
  if (!template) {
    return (
      <Page title="Workout">
        <Empty icon={null} title="Workout not found" />
      </Page>
    );
  }
  const lengths = library.lengths(template.family);
  const { indoor } = template;
  const steps = indoor.steps;
  return (
    <Page title={template.name} subtitle={CATEGORY_TITLES[template.category]}>
      <p className="secondary">{template.summary}</p>
      {lengths.length > 1 ? (
        <Segmented label="Length" value={template.id} options={lengths.map((t) => ({ value: t.id, title: minutes(t.indoor.durationSec / 60) }))} onChange={setId} />
      ) : null}
      <section className="card">
        <div className="metrics">
          <Metric value={minutes(indoor.durationSec / 60)} label="Duration" />
          <Metric value={String(Math.round(indoor.tss))} label="TSS" />
          <Metric value={indoor.intensityFactor.toFixed(2)} label="Intensity factor" />
        </div>
      </section>
      <section className="card stack">
        <h2>{ftp ? `Your targets at ${Math.round(ftp)} W FTP` : "Steps"}</h2>
        <WorkoutProfile steps={steps} ftp={ftp} />
        <StepList steps={steps} ftp={ftp} />
      </section>
      <section className="card stack">
        <h2>Time in zones</h2>
        <ZoneBars seconds={indoor.zoneSeconds} />
      </section>
      {signedIn ? (
        <div>
          <Link to={`/ride?workout=${encodeURIComponent(template.id)}`} className="button button-primary">
            <Bike size={16} aria-hidden="true" /> Ride it
          </Link>
        </div>
      ) : (
        <p className="secondary small row">
          <Laptop size={16} aria-hidden="true" /> Sign in to ride it in Zephyr Ride.
        </p>
      )}
    </Page>
  );
}
