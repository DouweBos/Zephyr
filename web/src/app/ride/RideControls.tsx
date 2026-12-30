// The ride's controls in glass along the bottom: pause, the camera, devices, manual power and End.
import { useState } from "react";
import { Bluetooth, Camera, Minus, Pause, Play, Plus, Square } from "lucide-react";
import { DEVICE_ROLES } from "./driver";
import { useRide } from "./store";

export const CAMERAS = ["Chase", "Rider's eye", "Roadside", "Drone", "High", "Side"];

export function RideControls({ bluetooth, name }: { bluetooth: boolean; name: (role: number) => string | null }) {
  const { phase, manual, watts, camera, devices } = useRide();
  const { togglePause, requestEnd, nudgePower, setCamera, connect, disconnect } = useRide.getState();
  const [devicesOpen, setDevicesOpen] = useState(false);
  const paused = phase === "paused";
  const canPause = phase === "riding" || phase === "paused";
  return (
    <div className="hud-controls">
      {devicesOpen ? (
        <section className="hud-panel hud-devices" aria-label="Devices">
          {bluetooth ? (
            DEVICE_ROLES.map((d) => {
              const on = (devices & (1 << d.role)) !== 0;
              return (
                <div key={d.role} className="row spread">
                  <span>
                    {d.title}
                    {on ? <span className="secondary small"> · {name(d.role) ?? "Connected"}</span> : null}
                  </span>
                  <button type="button" className="button button-small button-secondary" onClick={() => (on ? disconnect(d.role) : void connect(d.role))}>
                    {on ? "Disconnect" : "Connect"}
                  </button>
                </div>
              );
            })
          ) : (
            <p className="small">This browser can't connect Bluetooth devices. Use Chrome or Edge to ride with a trainer.</p>
          )}
        </section>
      ) : null}
      <div className="hud-panel hud-bar">
        <button type="button" className="icon-button" onClick={togglePause} disabled={!canPause} aria-label={paused ? "Resume" : "Pause"}>
          {paused ? <Play size={20} aria-hidden="true" /> : <Pause size={20} aria-hidden="true" />}
        </button>
        <button type="button" className="icon-button" onClick={() => setCamera(camera + 1)} aria-label={`Camera: ${CAMERAS[camera]}. Next camera`}>
          <Camera size={20} aria-hidden="true" />
        </button>
        <button type="button" className="icon-button" aria-pressed={devicesOpen} onClick={() => setDevicesOpen(!devicesOpen)} aria-label="Devices">
          <Bluetooth size={20} aria-hidden="true" />
        </button>
        {manual ? (
          <div className="manual-power" role="group" aria-label="Your power">
            <button type="button" className="icon-button" onClick={() => nudgePower(-10)} aria-label="Less power">
              <Minus size={18} aria-hidden="true" />
            </button>
            <span className="mono" aria-live="polite">
              {watts} W
            </span>
            <button type="button" className="icon-button" onClick={() => nudgePower(10)} aria-label="More power">
              <Plus size={18} aria-hidden="true" />
            </button>
          </div>
        ) : null}
        <button type="button" className="button button-small button-danger" onClick={requestEnd} disabled={phase === "finished"}>
          <Square size={14} aria-hidden="true" /> End
        </button>
      </div>
    </div>
  );
}
