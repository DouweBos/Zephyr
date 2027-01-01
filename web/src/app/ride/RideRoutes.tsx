// Zephyr Ride's route list (`/ride`): the three ways to start — a pacer's group, a route ridden free, or a workout
// (the one a link carried, or one picked from the library) — with the week's challenges, the styles and a card per route.
import { useEffect, useState } from "react";
import { Bluetooth, BluetoothOff, Dumbbell, Mountain, Play, Users } from "lucide-react";
import { km, minutes } from "../lib/format";
import { Link } from "../lib/Link";
import { useRoute } from "../lib/router";
import { Failure, Page, Skeleton } from "../shell/states";
import { WorkoutProfile } from "../ui/WorkoutProfile";
import { routeById, STYLES, useWorldClimbs, useWorldRoutes, WORKOUT_ROUTE, type RouteStyle } from "./catalog";
import { useRider, useRideWorkout, workoutQuery } from "./context";
import { pacerRouteName, pacerZone, usePacers } from "./pacers";
import { RideChallenges } from "./RideChallenges";
import { RouteProfile } from "./RouteProfile";

export const hasWebBluetooth = () => typeof navigator !== "undefined" && "bluetooth" in navigator;

export function RideRoutes() {
  const { query } = useRoute();
  const [style, setStyle] = useState<RouteStyle | "all">("all");
  const { loading, workout } = useRideWorkout(query);
  const carry = workoutQuery(query);
  const world = useWorldRoutes();
  useEffect(() => void useWorldRoutes.getState().load(), []);
  const pacers = usePacers((s) => s.pacers);
  useEffect(() => void usePacers.getState().load(), []);
  const climbs = useWorldClimbs((s) => s.climbs);
  useEffect(() => void useWorldClimbs.getState().load(), []);
  const listed = (climbs ?? []).filter((c) => routeById(world.routes, c.routeID));
  const climbSection = listed.length > 0 && (style === "all" || style === "classic");
  // With the climbs' own section showing, the grid holds Aeolia's loops.
  const shown = (world.routes ?? []).filter((r) => (style === "all" || r.style === style) && !(climbSection && listed.some((c) => c.routeID === r.id)));
  const suggested = routeById(world.routes, WORKOUT_ROUTE);
  const bluetooth = hasWebBluetooth();
  const rider = useRider();
  // A pacer's ride is their group's, in no workout: only the device keys go along.
  const devicesQuery = workoutQuery(new URLSearchParams([...query].filter(([k]) => k === "trainer" || k === "webgl")));

  return (
    <Page title="Zephyr Ride" subtitle="Ride Aeolia in your browser">
      {loading ? <Skeleton height={180} /> : null}
      <RideChallenges carry={carry} />
      {workout ? (
        <section className="card stack" aria-label="Start a workout">
          <div className="row spread wrap">
            <div>
              <h2>Start a workout</h2>
              <p className="secondary small mono">
                {workout.template.name} · {minutes(Math.round(workout.template.indoor.durationSec / 60))}
              </p>
            </div>
            {suggested ? (
              <Link to={`/ride/${suggested.id}${carry}`} className="button button-primary">
                <Play size={16} aria-hidden="true" /> Ride it on {suggested.name}
              </Link>
            ) : null}
          </div>
          <WorkoutProfile steps={workout.template.indoor.steps} />
          <p className="secondary small">Flat roads keep the effort in the intervals. Or pick any route below and the workout rides along it.</p>
        </section>
      ) : null}
      {!workout && !loading ? (
        <section className="card row spread wrap" aria-label="Start a workout">
          <div className="row">
            <Dumbbell size={18} className="secondary" aria-hidden="true" />
            <div>
              <h2>Start a workout</h2>
              <p className="secondary small">Ride one from the library on any route, in no group.</p>
            </div>
          </div>
          <Link to="/library" className="button button-secondary">
            Pick a workout
          </Link>
        </section>
      ) : null}
      <section className="card stack" aria-label="Ride with a pacer">
        <div className="row">
          <Users size={18} className="secondary" aria-hidden="true" />
          <h2>Ride with a pacer</h2>
        </div>
        <p className="secondary small">Six pacers ride their own route all day, each with a group behind them. You start in the group, wherever it is now.</p>
        <div className="pacer-list">
          {(pacers ?? []).map((p) => (
            <Link
              key={p.id}
              to={`/ride/${p.routeID}${devicesQuery ? `${devicesQuery}&` : "?"}pacer=${p.id}`}
              className="pacer-row card-link"
              aria-label={`Ride with ${p.name}, ${p.wattsPerKg.toFixed(1)} watts per kilo on ${pacerRouteName(p, world.routes)}, ${pacerZone(p, rider.ftp, rider.kg)} for you`}
            >
              <span className="mono pacer-wkg">{p.wattsPerKg.toFixed(1)}</span>
              <span className="grow">
                <strong>{p.name}</strong> <span className="secondary small mono">{p.country}</span>
                <span className="secondary small"> · {pacerRouteName(p, world.routes)}</span>
              </span>
              <span className="secondary small">{pacerZone(p, rider.ftp, rider.kg)}</span>
            </Link>
          ))}
        </div>
      </section>
      <div className="banner tone-accent" role="note">
        {bluetooth ? <Bluetooth size={18} aria-hidden="true" /> : <BluetoothOff size={18} aria-hidden="true" />}
        <span>
          {bluetooth
            ? "Connect your trainer, power meter or heart rate strap once the ride opens. Without one, you ride on a power you set."
            : "This browser can't connect a trainer: use Chrome or Edge for that. You can still ride on a power you set."}
        </span>
      </div>
      <h2>Free ride a route</h2>
      <div className="chips" role="group" aria-label="Route styles">
        {STYLES.map((s) => (
          <button key={s.value} type="button" className="chip" aria-pressed={style === s.value} onClick={() => setStyle(s.value)}>
            {s.title}
          </button>
        ))}
      </div>
      {world.routes === null && !world.error ? <Skeleton height={120} count={3} /> : null}
      {world.error ? <Failure message={world.error} retry={() => void useWorldRoutes.getState().load()} /> : null}
      {climbSection ? (
        <section className="stack" aria-label="Classic climbs">
          <h3>Classic climbs</h3>
          <div className="route-grid">
            {listed.map((c) => {
              const route = routeById(world.routes, c.routeID)!;
              return (
                <Link key={c.segmentID} to={`/ride/${c.routeID}${carry}`} className="card route-card card-link" aria-label={`Ride ${c.name}, ${c.side}, ${c.lengthKm} km at ${c.averagePct}%`}>
                  <div className="row spread">
                    <h3>{c.name}</h3>
                    <Mountain size={16} className="secondary" aria-hidden="true" />
                  </div>
                  <p className="secondary small">
                    {c.side}, {c.country} · Gate on Summit Isle
                  </p>
                  <p className="secondary small mono">
                    {c.lengthKm.toFixed(1)} km · {Math.round(c.gainM)} m · {c.averagePct.toFixed(1)}% avg · {Math.round(c.maxPct)}% max
                  </p>
                  <RouteProfile heights={route.profile} label={`${c.name}'s elevation profile`} height={40} />
                </Link>
              );
            })}
          </div>
          <p className="secondary small">Roads and heights © OpenStreetMap contributors and Copernicus.</p>
        </section>
      ) : null}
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
