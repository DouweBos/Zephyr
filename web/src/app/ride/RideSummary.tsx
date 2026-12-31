// The finished ride over the world: its numbers, and whether it's saved to the training.
import { CheckCircle2, Download, Loader2, RefreshCw, TriangleAlert } from "lucide-react";
import { download, safeFileName } from "../lib/download";
import { clock, km } from "../lib/format";
import { Link } from "../lib/Link";
import { Metric } from "../ui/TodayCards";
import { RideMoment } from "./RideMoment";
import { useRide } from "./store";

export function RideSummary({ onDone }: { onDone: () => void }) {
  const { summary, upload, context } = useRide();
  const { save, fitFile } = useRide.getState();
  const a = summary?.activity;
  const fit = () => {
    const bytes = fitFile();
    if (bytes) download(`${safeFileName(a?.name ?? "ride")}.fit`, new Uint8Array(bytes), "application/vnd.ant.fit");
  };
  return (
    <div className="ride-overlay">
      <section className="card stack ride-summary" role="dialog" aria-modal="true" aria-labelledby="ride-summary-title">
        <h2 id="ride-summary-title">{a?.name ?? context?.routeName ?? "Ride"}</h2>
        {a ? (
          <div className="metrics">
            <Metric value={clock(a.durationSec)} label="Time" />
            <Metric value={km(a.distanceM ?? 0)} label="Distance" />
            <Metric value={`${Math.round(a.elevationM ?? 0)} m`} label="Climbed" />
            {a.avgPower ? <Metric value={`${Math.round(a.avgPower)} W`} label="Average power" /> : null}
            {a.normalizedPower ? <Metric value={`${Math.round(a.normalizedPower)} W`} label="Normalized power" /> : null}
            {a.tss ? <Metric value={String(Math.round(a.tss))} label="TSS" /> : null}
            {a.avgHeartRate ? <Metric value={`${Math.round(a.avgHeartRate)} bpm`} label="Average heart rate" /> : null}
          </div>
        ) : null}
        {(summary?.groupTimes ?? [])
          .filter((t) => t.seconds >= 60)
          .map((t) => (
            <p key={t.pacer} className="secondary">
              Rode with {t.pacer}'s group for {Math.round(t.seconds / 60)} min
            </p>
          ))}
        {upload.state === "tooShort" ? <p className="secondary">Under a minute, so there's nothing to save.</p> : null}
        {upload.state === "manual" ? (
          <div className="banner tone-accent" role="note">
            <TriangleAlert size={18} aria-hidden="true" />
            <span className="grow">Ridden on a power you set, not a trainer, so it isn't saved to your training.</span>
            <button type="button" className="button button-small button-secondary" onClick={() => void save()}>
              Save anyway
            </button>
          </div>
        ) : null}
        {upload.state === "saving" || upload.state === "none" ? (
          <p className="row secondary" aria-live="polite">
            <Loader2 size={16} className="spin" aria-hidden="true" /> Saving to your training
          </p>
        ) : null}
        {upload.state === "saved" ? (
          <p className="row" aria-live="polite">
            <CheckCircle2 size={18} className="done-check" aria-hidden="true" /> Saved. Your plan has it.{" "}
            <Link to={`/activities/${encodeURIComponent(upload.activityId)}`} onClick={onDone}>
              View the ride
            </Link>
          </p>
        ) : null}
        {upload.state === "saved" && upload.progress ? <RideMoment moment={upload.progress} /> : null}
        {upload.state === "failed" ? (
          <div className="banner tone-danger" role="alert">
            <TriangleAlert size={18} aria-hidden="true" />
            <div className="grow stack">
              <span>Couldn't save this ride. {upload.message}</span>
              <div className="row wrap">
                <button type="button" className="button button-small button-secondary" onClick={() => void save()}>
                  <RefreshCw size={14} aria-hidden="true" /> Try again
                </button>
                <button type="button" className="button button-small button-plain" onClick={fit}>
                  <Download size={14} aria-hidden="true" /> Download FIT
                </button>
              </div>
            </div>
          </div>
        ) : null}
        <div className="row wrap">
          <button type="button" className="button button-primary" onClick={onDone} disabled={upload.state === "saving"}>
            Done
          </button>
          {a && upload.state !== "failed" ? (
            <button type="button" className="button button-plain" onClick={fit}>
              <Download size={16} aria-hidden="true" /> Download FIT
            </button>
          ) : null}
        </div>
      </section>
    </div>
  );
}
