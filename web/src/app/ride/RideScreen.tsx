// A ride (`/ride/:routeId`): the world drawn by the engine filling the window, the HUD and controls over it, the
// loading card until the island round the start is in, and the summary at the end.
import { useEffect, useRef, useState } from "react";
import { MonitorX, X } from "lucide-react";
import { clock, km } from "../lib/format";
import { Link } from "../lib/Link";
import { navigate, useRoute } from "../lib/router";
import { routeById, useWorldRoutes } from "./catalog";
import { useRider, useRideWorkout, workoutQuery } from "./context";
import type { RideDriver } from "./driver";
import { openEngineRide } from "./engine";
import { pacerById, usePacers } from "./pacers";
import { RideControls } from "./RideControls";
import { RideHud } from "./RideHud";
import { RideSummary } from "./RideSummary";
import { useRide, rideSetup, type RideContext } from "./store";
import "./ride.css";

/** How the screen gets its ride; the tests stand a fake driver in. */
export type RideOpener = (canvas: HTMLCanvasElement, context: RideContext, query: URLSearchParams) => Promise<RideDriver>;

const engineOpener: RideOpener = (canvas, context, query) =>
  openEngineRide(canvas, {
    routeId: context.routeId,
    setup: (route) => rideSetup(context, route),
    webgl: query.get("webgl") === "1",
    mockDevices: query.get("trainer") === "mock",
    onStage: (stage) => useRide.setState({ stage }),
  });

let opener: RideOpener = engineOpener;
export function setRideOpener(next: RideOpener | null): void {
  opener = next ?? engineOpener;
}

export function RideScreen() {
  const { params, query } = useRoute();
  const routes = useWorldRoutes((s) => s.routes);
  useEffect(() => void useWorldRoutes.getState().load(), []);
  const pacers = usePacers((s) => s.pacers);
  useEffect(() => void usePacers.getState().load(), []);
  const route = routeById(routes, params.routeId!);
  const rider = useRider();
  const { loading, workout } = useRideWorkout(query);
  const canvas = useRef<HTMLCanvasElement>(null);
  const [devices, setDevices] = useState<{ available: boolean; name: (role: number) => string | null }>({ available: false, name: () => null });
  const ride = useRide();
  const back = `/ride${workoutQuery(query)}`;
  const pacer = pacerById(pacers, Number(query.get("pacer")));

  const ready = !!route && rider.ready && !loading;
  useEffect(() => {
    if (!ready || !canvas.current) return;
    const context: RideContext = {
      routeId: route!.id,
      routeName: route!.name,
      ftp: rider.ftp,
      kg: rider.kg,
      thresholdHR: rider.thresholdHR,
      workout: workout ?? undefined,
      sessionId: workout?.sessionId,
      pacerId: pacer?.id,
    };
    const el = canvas.current;
    void useRide.getState().open(context, async () => {
      const d = await opener(el, context, query);
      setDevices({ available: d.bluetooth.available, name: (role) => d.bluetooth.name(role) });
      return d;
    });
    return () => useRide.getState().close();
    // Opened once per route and workout; the query's other keys don't restart a ride.
  }, [ready, route?.id, workout?.template.id, workout?.sessionId, pacer?.id]);

  // Space pauses, ↑/↓ set the manual power (Shift for 50 W), 1 to 6 pick a camera and C steps through them.
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.target instanceof HTMLInputElement || e.metaKey || e.ctrlKey || e.altKey) return;
      const s = useRide.getState();
      if (e.key === " ") s.togglePause();
      else if (e.key === "ArrowUp" && s.manual) s.nudgePower(e.shiftKey ? 50 : 10);
      else if (e.key === "ArrowDown" && s.manual) s.nudgePower(e.shiftKey ? -50 : -10);
      else if (e.key >= "1" && e.key <= "6") s.setCamera(Number(e.key) - 1);
      else if (e.key === "c" || e.key === "C") s.setCamera(s.camera + 1);
      else return;
      e.preventDefault();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, []);

  // Leaving mid-ride asks first, as the ride isn't saved until it ends.
  useEffect(() => {
    const riding = ride.phase === "riding" || ride.phase === "paused";
    if (!riding) return;
    const onLeave = (e: BeforeUnloadEvent) => e.preventDefault();
    window.addEventListener("beforeunload", onLeave);
    return () => window.removeEventListener("beforeunload", onLeave);
  }, [ride.phase]);

  useEffect(() => {
    document.title = `${route?.name ?? "Ride"} · Zephyr Ride`;
  }, [route?.name]);

  const done = () => {
    useRide.getState().close();
    navigate(workout?.sessionId ? "/today" : back);
  };

  if (!route && routes === null) {
    return (
      <main className="ride-screen ride-message" aria-busy="true">
        <section className="card state-card">
          <h2>Loading the route</h2>
        </section>
      </main>
    );
  }

  if (!route) {
    return (
      <main className="ride-screen ride-message">
        <section className="card state-card">
          <h2>No route called {params.routeId}</h2>
          <Link to={back} className="button button-secondary">
            Back to the routes
          </Link>
        </section>
      </main>
    );
  }

  if (ride.phase === "unavailable") {
    return (
      <main className="ride-screen ride-message">
        <section className="card state-card" role="alert">
          <MonitorX size={28} className="secondary" aria-hidden="true" />
          <h2>Zephyr Ride can't run here</h2>
          <p className="secondary">{ride.error}</p>
          <p className="secondary small">Ride with Zephyr for Mac or the iPhone app instead.</p>
          <Link to={back} className="button button-secondary">
            Back to the routes
          </Link>
        </section>
      </main>
    );
  }

  const loadingCard = ride.phase === "loading" || (ride.phase === "waiting" && ride.progress < 1);
  const percent = Math.floor(Math.min(1, ride.progress) * 100);
  return (
    <main className="ride-screen" aria-label={`Riding ${route.name}`}>
      <canvas ref={canvas} className="ride-canvas" aria-hidden="true" />
      {ride.phase !== "loading" ? (
        <RideHud numbers={ride.numbers} status={ride.status} ftp={rider.ftp} profile={ride.profile} routeName={route.name} />
      ) : null}
      {ride.phase !== "loading" && ride.phase !== "finished" ? <RideControls bluetooth={devices.available} name={devices.name} /> : null}
      {ride.phase === "paused" ? (
        <div className="hud-chip" role="status">
          Paused
        </div>
      ) : null}
      {ride.phase === "waiting" && !loadingCard ? (
        <div className="hud-chip" role="status">
          {ride.manual && ride.watts === 0 ? "Set a power to start" : "Pedal to start"}
        </div>
      ) : null}
      {(ride.error || ride.deviceError) && ride.phase !== "loading" ? (
        <div className="hud-chip warning" role="alert">
          {ride.error || ride.deviceError}
        </div>
      ) : null}
      {loadingCard ? (
        <div className="ride-overlay">
          <section className="card stack ride-loading" aria-live="polite" aria-label="Loading Aeolia">
            <div className="row spread">
              <h2>Loading Aeolia</h2>
              <Link to={back} className="icon-button" aria-label="Close">
                <X size={18} aria-hidden="true" />
              </Link>
            </div>
            <p>{pacer ? `${route.name} · with ${pacer.name}'s group` : route.name}</p>
            <p className="secondary small">{ride.stage === "starting" ? "Starting Zephyr Ride" : `Building the island round you · ${percent}%`}</p>
            <div className="progress-bar" role="progressbar" aria-valuemin={0} aria-valuemax={100} aria-valuenow={ride.stage === "starting" ? 0 : percent}>
              <span style={{ width: `${ride.stage === "starting" ? 0 : percent}%` }} />
            </div>
            <p className="secondary small">The clock starts with you.</p>
          </section>
        </div>
      ) : null}
      {ride.confirmingEnd ? (
        <div className="ride-overlay">
          <section className="card stack ride-confirm" role="alertdialog" aria-modal="true" aria-labelledby="end-title">
            <h2 id="end-title">End this ride?</h2>
            <p className="secondary">
              {clock(ride.numbers?.seconds ?? 0)} and {km(ride.numbers?.distance ?? 0)} will be saved.
            </p>
            <div className="row wrap">
              <button type="button" className="button button-primary" onClick={() => useRide.getState().confirmEnd()}>
                End and save
              </button>
              <button type="button" className="button button-secondary" onClick={() => useRide.getState().keepRiding()}>
                Keep riding
              </button>
            </div>
          </section>
        </div>
      ) : null}
      {ride.phase === "finished" ? <RideSummary onDone={done} /> : null}
    </main>
  );
}
