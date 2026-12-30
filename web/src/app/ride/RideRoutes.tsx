// Zephyr Ride's route list (`/ride`): the workout a link carried, the styles, and a card per route.
import { useEffect, useState } from "react";
import { Bluetooth, BluetoothOff, Mountain, Play } from "lucide-react";
import { durationSec, stepsFor } from "../lib/engine";
import { km, minutes } from "../lib/format";
import { Link } from "../lib/Link";
import { useRoute } from "../lib/router";
import { Failure, Page, Skeleton } from "../shell/states";
import { WorkoutProfile } from "../ui/WorkoutProfile";
import { routeById, STYLES, useWorldRoutes, WORKOUT_ROUTE, type RouteStyle } from "./catalog";
import { useRideWorkout, workoutQuery } from "./context";
import { RouteProfile } from "./RouteProfile";

export const hasWebBluetooth = () => typeof navigator !== "undefined" && "bluetooth" in navigator;

export function RideRoutes() {
  const { query } = useRoute();
  const [style, setStyle] = useState<RouteStyle | "all">("all");
  const { loading, workout } = useRideWorkout(query);
  const carry = workoutQuery(query);
  const world = useWorldRoutes();
  useEffect(() => void useWorldRoutes.getState().load(), []);
  const shown = (world.routes ?? []).filter((r) => style === "all" || r.style === style);
  const suggested = routeById(world.routes, WORKOUT_ROUTE);
  const bluetooth = hasWebBluetooth();

  return (
    <Page title="Zephyr Ride" subtitle="Ride Aeolia in your browser">
      {loading ? <Skeleton height={180} /> : null}
      {workout ? (
        <section className="card stack" aria-label="Ride a workout">
          <div className="row spread wrap">
            <div>
              <h2>Ride a workout</h2>
              <p className="secondary small mono">
                {workout.template.name} · {minutes(Math.round(durationSec(workout.template, "indoor") / 60))}
              </p>
            </div>
            {suggested ? (
              <Link to={`/ride/${suggested.id}${carry}`} className="button button-primary">
                <Play size={16} aria-hidden="true" /> Ride it on {suggested.name}
              </Link>
            ) : null}
          </div>
          <WorkoutProfile steps={stepsFor(workout.template, "indoor")} />
          <p className="secondary small">Flat roads keep the effort in the intervals. Or pick any route below and the workout rides along it.</p>
        </section>
      ) : null}
      <div className="banner tone-accent" role="note">
        {bluetooth ? <Bluetooth size={18} aria-hidden="true" /> : <BluetoothOff size={18} aria-hidden="true" />}
        <span>
          {bluetooth
            ? "Connect your trainer, power meter or heart rate strap once the ride opens. Without one, you ride on a power you set."
            : "This browser can't connect a trainer: use Chrome or Edge for that. You can still ride on a power you set."}
        </span>
      </div>
      <div className="chips" role="group" aria-label="Route styles">
        {STYLES.map((s) => (
          <button key={s.value} type="button" className="chip" aria-pressed={style === s.value} onClick={() => setStyle(s.value)}>
            {s.title}
          </button>
        ))}
      </div>
      {world.routes === null && !world.error ? <Skeleton height={120} count={3} /> : null}
      {world.error ? <Failure message={world.error} retry={() => void useWorldRoutes.getState().load()} /> : null}
      <div className="route-grid">
        {shown.map((r) => (
          <Link key={r.id} to={`/ride/${r.id}${carry}`} className="card route-card card-link" aria-label={`Ride ${r.name}, ${km(r.lengthM)}, ${Math.round(r.gainM)} metres climbing`}>
            <div className="row spread">
              <h3>{r.name}</h3>
              {r.style === "classic" || r.style === "alpine" ? <Mountain size={16} className="secondary" aria-hidden="true" /> : null}
            </div>
            <p className="secondary small mono">
              {km(r.lengthM)} · {Math.round(r.gainM)} m · {STYLES.find((s) => s.value === r.style)?.title}
            </p>
            <RouteProfile heights={r.profile} label={`${r.name}'s elevation profile`} height={40} />
          </Link>
        ))}
      </div>
    </Page>
  );
}
