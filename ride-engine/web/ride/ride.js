// Ride mode (?ride=<route id>, ?ride=1 for polder-loop): rides a route of the world crate's library over the world the
// workers build, from &km= (or &start= metres), on manual power (&power=) until a trainer or power meter connects;
// &mockble=1 rides with mock Bluetooth devices. The ride waits, posed at its start, until the world round it is in.
import { Hud } from "./hud.js";
import { RideBluetooth } from "./bluetooth.js";
import { installMockBluetooth } from "./mock-ble.js";

const DAY_MS = 86400000;

export function routeId(params) {
  return params.get("ride") === "1" ? "polder-loop" : params.get("ride");
}

export async function startRide(engine, params, { routeJson, onRoute, onReady }) {
  const now = Date.now();
  const ftp = Number(params.get("ftp") ?? 250), kg = Number(params.get("kg") ?? 72);
  const startM = params.has("km") ? Number(params.get("km")) * 1000 : Number(params.get("start") ?? (params.get("ride") === "1" ? 3000 : 0));
  engine.start_ride(routeJson, startM, ftp, kg, Math.floor((now - Date.UTC(2001, 0, 1)) / DAY_MS), now / 1000);
  let watts = Number(params.get("power") ?? 200), manual = true, camera = Number(params.get("camera") ?? 0);
  const rpm = () => (watts > 0 ? Math.round(80 + Math.min(20, watts / 30)) : 0);
  engine.set_manual_power(watts, rpm());
  engine.set_camera(camera);

  const root = Object.assign(document.createElement("div"), { id: "hud" });
  document.body.append(root);

  const bt = new RideBluetooth(engine, params.get("mockble") === "1" ? installMockBluetooth() : navigator.bluetooth);
  const setPower = w => {
    watts = Math.max(0, Math.min(1500, Math.round(w)));
    if (manual) engine.set_manual_power(watts, rpm());
    hud.setManual(manual, watts);
  };
  const setManual = on => {
    manual = on;
    if (on) engine.set_manual_power(watts, rpm()); else engine.clear_manual_power();
    hud.setManual(manual, watts);
  };
  const setCamera = k => { camera = (k + 6) % 6; engine.set_camera(camera); };
  const hud = new Hud(root, {
    onRoute,
    onPower: setPower,
    onManual: () => setManual(!manual),
    onCamera: () => setCamera(camera + 1),
    onDevice: async role => {
      if (bt.connected(role)) return bt.disconnect(role);
      try {
        await bt.connect(role);
        // A trainer or power meter takes over from the slider.
        if (role <= 1) setManual(false);
      } catch (e) { console.warn("bluetooth", e); }
    },
  });
  bt.onchange = () => hud.setDevices(bt);
  hud.setDevices(bt);
  hud.setRoute(engine.route_name(), engine.route_profile(50), 50);
  hud.setManual(manual, watts);

  addEventListener("keydown", e => {
    if (e.target instanceof HTMLInputElement && e.key.startsWith("Arrow")) return;
    const step = e.shiftKey ? 50 : 10;
    if (e.key === "ArrowUp") setPower(watts + step);
    else if (e.key === "ArrowDown") setPower(watts - step);
    else if (e.key >= "1" && e.key <= "6") setCamera(Number(e.key) - 1);
    else if (e.key === "m") setManual(!manual);
    else return;
    e.preventDefault();
  });

  let shown = 0;
  const ride = {
    bt, hud, setPower, setManual, setCamera, ready: false,
    // Each frame: the ride runs on (held at its start until the world is in), Bluetooth writes go out and the HUD
    // reads ten times a second.
    frame(intervalMs, now) {
      if (!ride.ready) {
        engine.advance(0);
        ride.ready = engine.world_progress() >= 1;
        if (ride.ready) onReady?.();
      } else engine.advance(Math.min(intervalMs, 250) / 1000);
      bt.pump();
      if (now - shown > 100) { shown = now; hud.update(engine.ride_state()); }
    },
  };
  window.ride = ride;
  return ride;
}
