// A stand-in for navigator.bluetooth (?mockble=1): a smart trainer that answers FTMS control and holds ERG targets,
// feels SIM grades through a rider pushing `mock.watts`, a power meter reading 3% high, a cadence sensor and a strap.
// Testing never touches real hardware; `window.mockBle.log` keeps every write for checks.
const FULL = n => `0000${n.toLowerCase()}-0000-1000-8000-00805f9b34fb`;

class Characteristic extends EventTarget {
  constructor(uuid, properties, onwrite) {
    super();
    this.uuid = FULL(uuid);
    this.properties = { notify: false, indicate: false, write: false, ...properties };
    this.onwrite = onwrite;
    this.notifying = false;
  }
  async startNotifications() { this.notifying = true; return this; }
  async writeValueWithResponse(bytes) { await new Promise(r => setTimeout(r, 5)); this.onwrite?.(new Uint8Array(bytes)); }
  emit(bytes) {
    if (!this.notifying) return;
    this.value = new DataView(new Uint8Array(bytes).buffer);
    this.dispatchEvent(new Event("characteristicvaluechanged"));
  }
}

class Device extends EventTarget {
  constructor(name, services) {
    super();
    this.name = name;
    const device = this;
    this.gatt = {
      connected: false,
      async connect() { this.connected = true; return this; },
      disconnect() { this.connected = false; device.dispatchEvent(new Event("gattserverdisconnected")); },
      async getPrimaryServices() {
        return Object.entries(services).map(([uuid, cs]) => ({ uuid: FULL(uuid), getCharacteristics: async () => cs }));
      },
    };
  }
}

const le16 = v => [v & 0xff, (v >> 8) & 0xff];

export function installMockBluetooth() {
  const mock = { watts: 220, rpm: 88, log: [], erg: null, grade: 0, crr: 0.004, control: false, started: false, devices: [] };
  const write = (name, bytes) => mock.log.push({ device: name, bytes: [...bytes] });

  function trainer() {
    let cp;
    cp = new Characteristic("2AD9", { write: true, indicate: true }, bytes => {
      write("trainer", bytes);
      const op = bytes[0];
      if (op === 0x00) mock.control = true;
      if (op === 0x07) mock.started = true;
      if (op === 0x05) mock.erg = bytes[1] | (bytes[2] << 8);
      if (op === 0x01) mock.erg = null;
      if (op === 0x11) {
        mock.erg = null;
        mock.grade = new DataView(bytes.buffer).getInt16(3, true) / 10000;
        mock.crr = bytes[5] / 10000;
      }
      cp.emit([0x80, op, 0x01]);
    });
    const data = new Characteristic("2AD2", { notify: true });
    const device = new Device("Mock KICKR", { "1826": [data, cp] });
    // A rider pushes harder up a SIM grade; in ERG the trainer holds the target.
    mock.trainerPower = () => Math.round(mock.erg ?? Math.max(0, mock.watts * (1 + 3 * mock.grade)));
    setInterval(() => {
      const power = mock.trainerPower();
      // Flat-road speed for that power (½ρCdA ≈ 0.2), in 0.01 km/h.
      const kph = Math.round(Math.cbrt(Math.max(power, 0) / 0.2) * 360);
      const flags = 0x0004 | 0x0040;
      data.emit([...le16(flags), ...le16(Math.min(kph, 6000)), ...le16(mock.rpm * 2), ...le16(power)]);
    }, 250);
    return device;
  }

  function powerMeter() {
    const m = new Characteristic("2A63", { notify: true });
    let revs = 0, time = 0;
    setInterval(() => {
      revs = (revs + 1) & 0xffff;
      time = (time + Math.round(60 / mock.rpm * 1024)) & 0xffff;
      const power = Math.round((mock.trainerPower?.() ?? mock.watts) * 1.03);
      m.emit([...le16(0x20), ...le16(power), ...le16(revs), ...le16(time)]);
    }, 60000 / mock.rpm);
    return new Device("Mock pedals", { "1818": [m] });
  }

  function cadence() {
    const m = new Characteristic("2A5B", { notify: true });
    let revs = 0, time = 0;
    setInterval(() => {
      revs = (revs + 1) & 0xffff;
      time = (time + Math.round(60 / mock.rpm * 1024)) & 0xffff;
      m.emit([0x02, ...le16(revs), ...le16(time)]);
    }, 60000 / mock.rpm);
    return new Device("Mock cadence", { "1816": [m] });
  }

  function strap() {
    const m = new Characteristic("2A37", { notify: true });
    setInterval(() => m.emit([0x00, Math.round(110 + (mock.trainerPower?.() ?? mock.watts) / 5)]), 1000);
    return new Device("Mock strap", { "180D": [m] });
  }

  const makers = { "1826": trainer, "1818": powerMeter, "1816": cadence, "180d": strap };
  const bluetooth = {
    async getAvailability() { return true; },
    async requestDevice({ filters }) {
      const service = filters[0].services[0].slice(4, 8).toLowerCase();
      const device = makers[service]();
      mock.devices.push(device);
      return device;
    },
  };
  window.mockBle = mock;
  return bluetooth;
}
