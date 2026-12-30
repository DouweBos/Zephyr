// Web Bluetooth for the ride: a smart trainer (FTMS, or Cycling Power alone), a power meter, a cadence sensor and a
// heart rate strap. The engine's trainer link decides what to subscribe to and what to write; this only carries bytes.
import { RideEngine } from "../pkg/ride_web.js";

const FULL = n => `0000${n.toLowerCase()}-0000-1000-8000-00805f9b34fb`;
export const ROLES = [
  { id: 0, name: "Trainer", services: ["1826", "1818"] },
  { id: 1, name: "Power", services: ["1818"] },
  { id: 2, name: "Cadence", services: ["1816"] },
  { id: 3, name: "Heart rate", services: ["180D"] },
];
const ALL_SERVICES = ["1826", "1818", "1816", "180D"].map(FULL);

export const short = uuid => {
  const u = String(uuid).toUpperCase();
  return u.length === 36 && u.endsWith("-0000-1000-8000-00805F9B34FB") ? u.slice(4, 8) : u.replace(/^0X/, "");
};

export class RideBluetooth {
  constructor(engine, bluetooth = navigator.bluetooth) {
    this.engine = engine;
    this.bluetooth = bluetooth;
    // By role: the device and its characteristics by 16-bit UUID.
    this.devices = new Map();
    this.writing = Promise.resolve();
    this.onchange = () => {};
  }

  get available() { return !!this.bluetooth; }

  connected(role) { return this.devices.has(role); }

  name(role) { return this.devices.get(role)?.device.name ?? null; }

  async connect(role) {
    const spec = ROLES[role];
    const device = await this.bluetooth.requestDevice({
      filters: spec.services.map(s => ({ services: [FULL(s)] })),
      optionalServices: ALL_SERVICES,
    });
    device.addEventListener("gattserverdisconnected", () => this.lost(role, device));
    const server = await device.gatt.connect();
    const wanted = new Set(RideEngine.ble_notifications(role));
    const characteristics = new Map();
    for (const service of await server.getPrimaryServices()) {
      if (!ALL_SERVICES.includes(String(service.uuid).toLowerCase())) continue;
      for (const c of await service.getCharacteristics()) characteristics.set(short(c.uuid), c);
    }
    for (const [uuid, c] of characteristics) {
      if (!wanted.has(uuid) || !(c.properties.notify || c.properties.indicate)) continue;
      c.addEventListener("characteristicvaluechanged", e => {
        const v = e.target.value;
        this.engine.ble_notify(role, uuid, new Uint8Array(v.buffer, v.byteOffset, v.byteLength));
      });
      // Indications must be on before anything is written to a control point.
      await c.startNotifications();
    }
    this.devices.set(role, { device, characteristics });
    this.engine.ble_connected(role, device.name ?? spec.name, [...characteristics.keys()]);
    this.onchange();
    this.pump();
  }

  disconnect(role) {
    const entry = this.devices.get(role);
    if (entry) entry.device.gatt.disconnect();
    this.lost(role, entry?.device);
  }

  lost(role, device) {
    if (this.devices.get(role)?.device !== device) return;
    this.devices.delete(role);
    this.engine.ble_disconnected(role);
    this.onchange();
  }

  // The link's queued writes, one GATT operation at a time, in order.
  pump() {
    for (const w of this.engine.ble_writes()) {
      const c = this.devices.get(w.role)?.characteristics.get(w.characteristic);
      if (!c) continue;
      this.writing = this.writing.then(() => c.writeValueWithResponse(w.bytes)).catch(e => console.warn("write", w.characteristic, e));
    }
  }
}
