// The ride's HUD: the four numbers that matter large across the top, time and distance on the left, the grade on the
// right, and along the bottom the power source, the route's profile and the devices.
import { ROLES } from "./bluetooth.js";

const CAMERAS = ["Chase", "Eye", "Roadside", "Drone", "High", "Side"];
// Coggan's power zones by share of FTP.
const ZONES = [[0.55, "z1"], [0.75, "z2"], [0.9, "z3"], [1.05, "z4"], [1.2, "z5"], [1.5, "z6"], [Infinity, "z7"]];

const el = (tag, cls, html = "") => Object.assign(document.createElement(tag), { className: cls, innerHTML: html });

function metric(label, unit, cls = "") {
  const m = el("div", `metric ${cls}`, `<div class="value"><span class="n">--</span><span class="unit">${unit}</span></div><div class="label">${label}</div>`);
  m.set = text => { if (m.n.textContent !== text) m.n.textContent = text; };
  m.n = m.querySelector(".n");
  return m;
}

const clock = s => {
  s = Math.floor(s);
  const h = Math.floor(s / 3600), m = Math.floor(s / 60) % 60, ss = String(s % 60).padStart(2, "0");
  return h ? `${h}:${String(m).padStart(2, "0")}:${ss}` : `${m}:${ss}`;
};

export class Hud {
  constructor(root, { onPower, onManual, onCamera, onDevice, onRoute }) {
    this.root = root;
    root.innerHTML = "";
    const top = el("header", "hud-top"), bottom = el("footer", "hud-bottom");
    root.append(top, bottom);

    const ride = el("section", "panel ride-info");
    this.routeName = el(onRoute ? "button" : "div", onRoute ? "route-name link" : "route-name");
    if (onRoute) {
      this.routeName.setAttribute("aria-label", "Choose another route");
      this.routeName.onclick = () => onRoute();
    }
    this.time = metric("Time", "");
    this.distance = metric("Distance", "km");
    this.climbed = metric("Climbed", "m");
    const row = el("div", "row");
    row.append(this.time, this.distance, this.climbed);
    ride.append(this.routeName, row);

    const primary = el("section", "panel primary");
    this.power = metric("Power", "W", "power");
    this.zone = el("div", "zone-bar", "<i></i>");
    this.power.append(this.zone);
    this.speed = metric("Speed", "km/h");
    this.cadence = metric("Cadence", "rpm");
    this.heart = metric("Heart rate", "bpm", "heart");
    primary.append(this.power, this.speed, this.cadence, this.heart);

    const grade = el("section", "panel grade");
    this.grade = metric("Grade", "%", "grade-value");
    this.wedge = el("div", "wedge", `<svg viewBox="0 0 60 24" aria-hidden="true"><path d="M2 22 L58 22 L58 22 Z"/></svg>`);
    grade.append(this.wedge, this.grade);
    top.append(ride, primary, grade);

    const control = el("section", "panel control");
    this.mode = el("button", "chip", "Manual");
    this.mode.setAttribute("aria-label", "Ride on manual power");
    this.mode.onclick = () => onManual();
    this.slider = Object.assign(el("input", "slider"), { type: "range", min: 0, max: 800, step: 5 });
    this.slider.setAttribute("aria-label", "Manual power in watts");
    this.slider.oninput = () => onPower(Number(this.slider.value));
    this.target = el("div", "target");
    control.append(el("div", "control-head", ""), this.slider, el("div", "hint", "<kbd>↑</kbd><kbd>↓</kbd> power &nbsp; <kbd>1</kbd>–<kbd>6</kbd> camera"));
    control.firstChild.append(this.mode, this.target);

    const profile = el("section", "panel profile");
    this.canvas = el("canvas", "");
    this.lap = el("div", "lap");
    profile.append(this.canvas, this.lap);

    const devices = el("section", "panel devices");
    this.buttons = ROLES.map(role => {
      const b = el("button", "device", `<span class="dot"></span><span class="device-name">${role.name}</span>`);
      b.setAttribute("aria-label", `Connect ${role.name}`);
      b.onclick = () => onDevice(role.id);
      devices.append(b);
      return b;
    });
    this.camera = el("button", "device camera", "");
    this.camera.setAttribute("aria-label", "Next camera");
    this.camera.onclick = () => onCamera();
    devices.append(this.camera);
    bottom.append(control, profile, devices);
    this.profileData = null;
  }

  setRoute(name, profile, step) {
    this.routeName.textContent = name;
    this.profileData = { heights: profile, step };
  }

  setManual(manual, watts) {
    this.slider.value = watts;
    this.slider.disabled = !manual;
  }

  setDevices(bt) {
    ROLES.forEach((role, k) => {
      const on = bt.connected(role.id);
      this.buttons[k].classList.toggle("on", on);
      this.buttons[k].querySelector(".device-name").textContent = on ? bt.name(role.id) : role.name;
      this.buttons[k].disabled = !bt.available;
      this.buttons[k].title = bt.available ? (on ? "Disconnect" : `Connect ${role.name}`) : "Web Bluetooth needs Chrome or Edge";
    });
  }

  update(s) {
    if (!s) return;
    const zone = ZONES.find(([top]) => s.power / s.ftp < top)[1];
    this.power.className = `metric power ${zone}`;
    this.zone.firstChild.style.width = `${Math.min(100, s.power / (s.ftp * 1.5) * 100)}%`;
    this.power.set(String(Math.round(s.power)));
    this.speed.set(s.speed.toFixed(1));
    this.cadence.set(String(Math.round(s.cadence)));
    this.heart.set(Number.isNaN(s.heartRate) ? "--" : String(Math.round(s.heartRate)));
    this.heart.classList.toggle("none", Number.isNaN(s.heartRate));
    this.time.set(clock(s.elapsed));
    this.distance.set((s.distance / 1000).toFixed(2));
    this.climbed.set(String(Math.round(s.climbed)));
    const g = s.grade * 100;
    this.grade.set((Math.abs(g) < 0.05 ? 0 : g).toFixed(1));
    const steep = g < -2 ? "down" : g < 2 ? "flat" : g < 5 ? "g1" : g < 8 ? "g2" : "g3";
    this.grade.parentElement.className = `panel grade ${steep}`;
    const rise = Math.max(-20, Math.min(20, g * 1.6));
    this.wedge.querySelector("path").setAttribute("d", `M2 22 L58 22 L58 ${22 - Math.max(0, rise)} Z M2 ${22 + Math.min(0, rise)} L2 22 L58 22 Z`);
    const manual = s.manual === 1, control = (s.devices & 16) !== 0;
    this.mode.textContent = manual ? "Manual" : !Number.isNaN(s.ergTarget) ? "ERG" : control ? "SIM" : "Sensors";
    this.mode.classList.toggle("active", manual);
    this.target.textContent = manual ? `${this.slider.value} W` : !Number.isNaN(s.ergTarget) ? `${Math.round(s.ergTarget)} W target` : control ? "Trainer feels the road" : "";
    this.camera.innerHTML = `<span class="device-name">${CAMERAS[s.camera]}</span>`;
    this.lap.textContent = `Lap ${s.lap} · ${(s.routeM / 1000).toFixed(1)} of ${(s.routeLength / 1000).toFixed(1)} km · ${s.riders} riding`;
    this.drawProfile(s);
  }

  drawProfile(s) {
    const c = this.canvas, data = this.profileData;
    if (!data) return;
    const scale = Math.min(devicePixelRatio, 2), w = Math.round(c.clientWidth * scale), h = Math.round(c.clientHeight * scale);
    if (c.width !== w || c.height !== h) { c.width = w; c.height = h; }
    const ctx = c.getContext("2d"), hs = data.heights;
    let lo = Math.min(...hs), hi = Math.max(...hs);
    if (hi - lo < 30) { const mid = (hi + lo) / 2; lo = mid - 15; hi = mid + 15; }
    const x = k => k / (hs.length - 1) * w, y = v => h - 4 * scale - (v - lo) / (hi - lo) * (h - 10 * scale);
    const at = s.routeM / s.routeLength * (hs.length - 1);
    ctx.clearRect(0, 0, w, h);
    const area = (from, to, fill) => {
      ctx.beginPath();
      ctx.moveTo(x(from), h);
      for (let k = Math.floor(from); k <= Math.ceil(to); k++) ctx.lineTo(x(Math.min(Math.max(k, from), to)), y(hs[Math.min(k, hs.length - 1)]));
      ctx.lineTo(x(to), h);
      ctx.closePath();
      ctx.fillStyle = fill;
      ctx.fill();
    };
    area(0, hs.length - 1, "rgba(255,255,255,0.14)");
    area(0, at, "rgba(92,200,255,0.55)");
    ctx.fillStyle = "#fff";
    ctx.beginPath();
    ctx.arc(x(at), y(hs[Math.round(at)]), 4 * scale, 0, Math.PI * 2);
    ctx.fill();
  }
}
