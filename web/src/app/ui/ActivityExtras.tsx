// The activity detail's time in zones and laps, as the Mac's TimeInZonesCard and ActivityLapsCard show them.
import type { ActivityDetail } from "@zephyr/api";
import { clock } from "../lib/format";
import { HEART_RATE_ZONE_NAMES, ZoneBars } from "./charts";

const values = (zones: Record<string, number>, count: number) => Array.from({ length: count }, (_, i) => zones[String(i + 1)] ?? 0);
const filled = (zones: Record<string, number> | undefined) => Object.values(zones ?? {}).some((s) => s > 0);

/** Seconds per power zone and, beside them or alone, per heart-rate zone; nothing for a ride without either stream. */
export function ActivityZones({ zones }: { zones: ActivityDetail["zones"] | undefined }) {
  const power = filled(zones?.power);
  const heart = filled(zones?.heartRate);
  if (!zones || (!power && !heart)) return null;
  return (
    <section className="card stack" aria-label="Time in zones, this ride">
      <div className="row spread">
        <h2>Time in zones</h2>
        <span className="secondary small">This ride</span>
      </div>
      {power ? (
        <>
          {heart ? <h3 className="secondary small">Power</h3> : null}
          <ZoneBars seconds={values(zones.power, 7)} />
        </>
      ) : null}
      {heart ? (
        <>
          <h3 className="secondary small">Heart rate</h3>
          <ZoneBars seconds={values(zones.heartRate, 5)} names={HEART_RATE_ZONE_NAMES} kind="Heart rate zone" />
        </>
      ) : null}
    </section>
  );
}

/** Each lap's time, average power and heart rate; one lap over the whole ride is no laps. */
export function ActivityLaps({ laps }: { laps: ActivityDetail["laps"] }) {
  if (laps.length < 2) return null;
  return (
    <section className="card stack" aria-label="Laps">
      <h2>Laps</h2>
      <ol className="steps">
        {laps.map((lap, i) => (
          <li
            key={i}
            style={{ gridTemplateColumns: "24px 1fr auto auto" }}
            aria-label={`Lap ${i + 1}: ${clock(lap.durationSec)}${lap.avgPower !== undefined ? `, ${Math.round(lap.avgPower)} watts` : ""}${lap.avgHeartRate !== undefined ? `, ${Math.round(lap.avgHeartRate)} bpm` : ""}`}
          >
            <span className="mono secondary">{i + 1}</span>
            <span className="mono">{clock(lap.durationSec)}</span>
            <span className="mono">{lap.avgPower !== undefined ? `${Math.round(lap.avgPower)} W` : ""}</span>
            <span className="mono secondary" style={{ minWidth: 64, textAlign: "right" }}>
              {lap.avgHeartRate !== undefined ? `${Math.round(lap.avgHeartRate)} bpm` : ""}
            </span>
          </li>
        ))}
      </ol>
    </section>
  );
}

/** Strava's brand guidelines: exactly "View on Strava", in its orange, linking to the activity; only rides from Strava. */
export function stravaUrl(a: Pick<ActivityDetail, "source" | "externalId">): string | null {
  if (a.source !== "strava" || !a.externalId || !/^\d+$/.test(a.externalId)) return null;
  return `https://www.strava.com/activities/${a.externalId}`;
}
