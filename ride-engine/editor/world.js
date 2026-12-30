// The World view: the modelled world the server builds from the open design, drawn by the Ride engine, round a point
// on the ground to fly over, or followed on a ride along a route. Tiles stream in as the view moves.
import { store, on, getJSON, toWorld, toMap, toast, run } from "./store.js";
import { createEngine, backendName, feed, dress, fetchRetry } from "./engine.js";
import { TileKeys } from "./linkstream.js";
import { initPlace } from "./place.js";
import { wheelPixels } from "./geometry.js";

// Synthetic events (tests) have no pointer to capture.
const capture = (node, e) => { try { node.setPointerCapture(e.pointerId); } catch {} };
const $ = id => document.getElementById(id);
const cam = { x: 0, z: 0, ground: 30, yaw: 0.6, pitch: 0.55, distance: 3500 };
const keys = new Set();
const tiles = new TileKeys();
let engine = null, visible = false, loading = null, minimapView = null;
let request = { busy: false, at: null, queued: null, rebuild: false, force: false, error: null, retryAt: 0 };
let place = null, instancesRevision = null, editing = false;
let riding = null, frames = 0, fps = 0, lastFps = performance.now(), previous = 0;

function eye() {
  const d = cam.distance, p = cam.pitch;
  return [cam.x + Math.sin(cam.yaw) * Math.cos(p) * d, cam.ground + Math.sin(p) * d, cam.z + Math.cos(cam.yaw) * Math.cos(p) * d];
}

function applyCamera() {
  if (!engine) return;
  // The ride's haze above 1.5 km out would hide the island; riding keeps it as the ride has it.
  engine.set_air(riding ? 1 : Math.min(1, 1500 / cam.distance));
  if (riding) return;
  const h = engine.height_at(cam.x, cam.z);
  if (!Number.isNaN(h)) cam.ground += (h - cam.ground) * 0.25;
  let [ex, ey, ez] = eye();
  const under = engine.height_at(ex, ez);
  if (!Number.isNaN(under) && ey < under + 2) ey = under + 2;
  engine.look_at(ex, ey, ez, cam.x, cam.ground + Math.min(40, cam.distance * 0.02), cam.z, 55);
}

// Asks for the tiles round `at` (world x, z), one request at a time; the latest position wins.
function wantTiles(at, rebuild = false) {
  request.rebuild ||= rebuild;
  if (request.busy) { request.queued = at; return; }
  if (performance.now() < request.retryAt) return;
  const [mx, my] = [at[0], -at[1]];
  if (!request.rebuild && !request.force && request.at && Math.hypot(request.at[0] - mx, request.at[1] - my) < 100) return;
  request.force = false;
  request.busy = true;
  request.at = [mx, my];
  const body = JSON.stringify({ x: mx, y: my, have: request.rebuild ? [] : tiles.list(), rebuild: request.rebuild });
  const started = performance.now();
  request.rebuild = false;
  fetch("/api/world/tiles", { method: "POST", body })
    .catch(e => { throw new Error(`/api/world/tiles: ${e.message}`); })
    .then(r => feed(engine, r, chunk => tiles.push(chunk), "/api/world/tiles"))
    .then(() => { request.took = performance.now() - started; request.error = null; place?.tilesArrived(); })
    .catch(e => {
      // Asked again shortly; what arrived whole stays.
      console.warn(e);
      request.error = e.message;
      request.force = true;
      request.retryAt = performance.now() + 2000;
    })
    .finally(() => {
      request.busy = false;
      if (request.queued) { const q = request.queued; request.queued = null; wantTiles(q); }
    });
}

function frame(now) {
  if (!visible) return;
  const dt = previous ? Math.min(0.1, (now - previous) / 1000) : 0;
  previous = now;
  frames++;
  if (now - lastFps > 1000) { fps = frames * 1000 / (now - lastFps); frames = 0; lastFps = now; }
  move(dt);
  if (riding) {
    engine.advance(dt);
    const [fx, , fz] = engine.focus();
    cam.x = fx; cam.z = fz;
    const s = engine.ride_state();
    riding.status = s ? `${riding.name} · ${(s.routeM / 1000).toFixed(2)} of ${(s.routeLength / 1000).toFixed(1)} km · ${s.speed.toFixed(1)} km/h · ${(s.grade * 100).toFixed(1)}%` : "";
  }
  applyCamera();
  wantTiles([cam.x, cam.z]);
  try { engine.render(previous ? dt * 1000 : 16); } catch (e) { console.warn(e); }
  const [mx, my] = toMap(cam.x, cam.z);
  $("world-status").textContent = `${backendName(engine)} · ${engine.tiles()} tiles${request.busy ? " · building" : ""}${request.error ? ` · tiles failed, retrying (${request.error})` : ""} · ${fps.toFixed(0)} fps · ${mx.toFixed(2)}, ${my.toFixed(2)} km${riding ? ` · ${riding.status}` : ` · ${Math.round(cam.distance)} m out`}`;
  placeDot(mx, my);
  requestAnimationFrame(frame);
}

// WASD and arrows move the point looked at, Q and E turn, at a speed that grows with height.
function move(dt) {
  if (riding || !keys.size) return;
  const speed = Math.max(20, cam.distance * 0.8) * dt;
  const f = (keys.has("w") || keys.has("arrowup") ? 1 : 0) - (keys.has("s") || keys.has("arrowdown") ? 1 : 0);
  const r = (keys.has("d") || keys.has("arrowright") ? 1 : 0) - (keys.has("a") || keys.has("arrowleft") ? 1 : 0);
  cam.x += (-Math.sin(cam.yaw) * f + Math.cos(cam.yaw) * r) * speed;
  cam.z += (-Math.cos(cam.yaw) * f - Math.sin(cam.yaw) * r) * speed;
  cam.yaw += ((keys.has("q") ? 1 : 0) - (keys.has("e") ? 1 : 0)) * dt * 1.2;
}

function controls() {
  const canvas = $("world-canvas");
  let drag = null;
  canvas.addEventListener("contextmenu", e => e.preventDefault());
  canvas.addEventListener("pointerdown", e => {
    capture(canvas, e);
    canvas.focus();
    if (!riding && place?.pointer.down(e)) { drag = { gizmo: true }; return; }
    drag = { x: e.clientX, y: e.clientY, x0: e.clientX, y0: e.clientY, pan: e.shiftKey || e.button === 2 };
  });
  canvas.addEventListener("pointerup", e => {
    const was = drag;
    drag = null;
    if (was?.gizmo) { place.pointer.up(e); return; }
    if (was && !riding && e.button === 0 && Math.hypot(e.clientX - was.x0, e.clientY - was.y0) < 4) place?.pointer.click(e);
  });
  canvas.addEventListener("pointermove", e => {
    if (!riding && (drag?.gizmo || !drag) && place?.pointer.move(e)) return;
    if (!drag || riding) return;
    const [dx, dy] = [e.clientX - drag.x, e.clientY - drag.y];
    drag.x = e.clientX; drag.y = e.clientY;
    if (drag.pan) {
      const k = cam.distance / canvas.clientHeight * 1.2;
      cam.x += (-Math.cos(cam.yaw) * dx - Math.sin(cam.yaw) * dy) * k;
      cam.z += (Math.sin(cam.yaw) * dx - Math.cos(cam.yaw) * dy) * k;
    } else {
      cam.yaw -= dx * 0.005;
      cam.pitch = Math.max(0.03, Math.min(1.5, cam.pitch + dy * 0.004));
    }
  });
  canvas.addEventListener("wheel", e => { e.preventDefault(); if (!riding) cam.distance = Math.max(12, Math.min(40000, cam.distance * Math.exp(wheelPixels(e) * 0.0015))); }, { passive: false });
  canvas.addEventListener("keydown", e => { if (!place?.key(e)) keys.add(e.key.toLowerCase()); });
  canvas.addEventListener("keyup", e => keys.delete(e.key.toLowerCase()));
  canvas.addEventListener("blur", () => keys.clear());
  $("minimap").addEventListener("click", e => {
    if (!minimapView) return;
    const r = e.target.getBoundingClientRect();
    const [x0, y0, x1, y1] = minimapView;
    jump(x0 + (e.clientX - r.left) / r.width * (x1 - x0), y1 - (e.clientY - r.top) / r.height * (y1 - y0), 900);
  });
  $("world-home").onclick = () => { stopRide(); Object.assign(cam, { yaw: 0.25, pitch: 0.85, distance: 26000 }); jump(-0.5, 0, 26000); };
  $("ride").onclick = () => (riding ? stopRide() : ride($("route-pick").value));
  $("power").oninput = () => { $("power-value").textContent = `${$("power").value} W`; setPower(); };
  $("camera").onclick = () => { if (riding) { riding.camera = (riding.camera + 1) % 6; engine.set_camera(riding.camera); } };
}

function placeDot(x, y) {
  if (!minimapView) return;
  const img = $("minimap"), dot = $("minimap-dot");
  const [x0, y0, x1, y1] = minimapView;
  const parent = img.offsetParent.getBoundingClientRect(), r = img.getBoundingClientRect();
  dot.style.left = `${r.left - parent.left + (x - x0) / (x1 - x0) * r.width}px`;
  dot.style.top = `${r.top - parent.top + (y1 - y) / (y1 - y0) * r.height}px`;
}

// Hidden until a map has loaded, so a failed one shows no broken image; the next design change tries again.
async function minimap() {
  try {
    const r = await fetchRetry(`/api/map.png?size=440&r=${store.revision}`);
    if (!r.ok) throw new Error(`${r.status}`);
    const view = JSON.parse(r.headers.get("X-View"));
    const img = $("minimap");
    URL.revokeObjectURL(img.src);
    img.src = URL.createObjectURL(await r.blob());
    minimapView = view;
    img.hidden = $("minimap-dot").hidden = false;
  } catch (e) {
    console.warn("the small map didn't load", e);
  }
}

// Drops the tiles an instance edit touched ([[x, y], …] in 256 m tiles), with the 1 and 4 km tiles over them that
// draw their far twins, and asks for them again.
function refetch(list) {
  for (const [x, y] of list) {
    for (const level of [0, 1]) tiles.keys.delete(`${level},${x},${y}`);
    tiles.keys.delete(`2,${Math.floor(x / 4)},${Math.floor(y / 4)}`);
    tiles.keys.delete(`3,${Math.floor(x / 16)},${Math.floor(y / 16)}`);
  }
  request.force = true;
  wantTiles([cam.x, cam.z]);
}

// One instance command; its touched tiles come back through the "answer" event.
async function edit(command, args) {
  editing = true;
  try { return await run(command, args); } finally { editing = false; }
}

// Looks at map point `x`, `y` (km), landing on the ground there.
export async function jump(x, y, distance) {
  stopRide();
  [cam.x, cam.z] = toWorld(x, y);
  if (distance) cam.distance = distance;
  else if (cam.distance > 2500) cam.distance = 600;
  try { cam.ground = (await getJSON(`/api/world/ground?x=${x * 1000}&y=${y * 1000}`)).height; } catch {}
  wantTiles([cam.x, cam.z]);
}

function setPower() {
  if (!riding) return;
  const w = Number($("power").value);
  engine.set_manual_power(w, w > 0 ? Math.round(80 + Math.min(20, w / 30)) : 0);
}

async function ride(id) {
  if (!id) return;
  await loading;
  const route = await getJSON(`/api/world/route?id=${encodeURIComponent(id)}`);
  if (!riding?.rider) await feed(engine, await fetchRetry("/api/world/rider"), null, "/api/world/rider");
  const now = Date.now();
  engine.start_ride(JSON.stringify(route), 0, 250, 72, Math.floor((now - Date.UTC(2001, 0, 1)) / 86400000), now / 1000);
  riding = { id, name: route.name, camera: 0, rider: true, status: "" };
  place.clear();
  $("world-help").hidden = true;
  $("route-pick").value = id;
  engine.set_camera(0);
  setPower();
  const p = route.points[0];
  [cam.x, cam.z] = toWorld(p[1] / 1000, p[2] / 1000);
  wantTiles([cam.x, cam.z]);
  $("ride").textContent = "Stop";
  $("power-box").hidden = $("camera").hidden = false;
}

function stopRide() {
  if (!riding) return;
  engine.stop_ride();
  riding = null;
  Object.assign(cam, { distance: 300, pitch: 0.45 });
  $("ride").textContent = "Ride";
  $("power-box").hidden = $("camera").hidden = true;
  $("world-help").hidden = false;
}

// A request's whole body, tried again when the connection drops part way.
async function fetchBytes(url, tries = 3) {
  for (let attempt = 1; ; attempt++) {
    try {
      const r = await fetchRetry(url);
      if (!r.ok) throw new Error(`${url}: ${r.status} ${await r.text()}`);
      return new Uint8Array(await r.arrayBuffer());
    } catch (e) {
      if (attempt >= tries) throw new Error(e.message.startsWith(url) ? e.message : `${url}: ${e.message}`);
    }
  }
}

const loaded = { dress: false, base: false, routes: false };

// The world's dressing, its base (scenery models and land cover) and its routes, each step once.
async function load() {
  const status = $("world-status");
  if (!loaded.dress) {
    const failed = await dress(engine, (n, total) => { status.textContent = `Loading models · ${n} of ${total}`; });
    loaded.dress = true;
    if (failed.length) toast(`${failed.length} model file${failed.length > 1 ? "s" : ""} didn't load (${failed[0]}); the world draws without ${failed.length > 1 ? "them" : "it"}`);
  }
  if (!loaded.base) {
    status.textContent = "Building the world (the first time after a bake takes a while)";
    engine.feed(await fetchBytes("/api/world/base"));
    loaded.base = true;
  }
  if (!loaded.routes) {
    status.textContent = "Loading the routes";
    const routes = await getJSON("/api/world/routes");
    $("route-pick").replaceChildren(...routes.map(r => new Option(`${r.name} · ${r.km} km`, r.id)));
    loaded.routes = true;
  }
}

async function start() {
  const canvas = $("world-canvas");
  try {
    $("world-status").textContent = "Starting the engine";
    engine = await createEngine(canvas);
  } catch (e) {
    $("world-status").textContent = `This browser can't draw the world (${e.message ?? e})`;
    throw e;
  }
  window.worldEngine = engine;
  engine.enable_picking();
  place = initPlace({ engine: () => engine, distance: () => cam.distance, edit });
  window.worldPlace = place;
  window.worldView = { cam, jump };
  // A failed step says what failed and waits for Retry, picking up where it stopped.
  for (;;) {
    try {
      await load();
      break;
    } catch (e) {
      console.warn(e);
      $("world-status").textContent = `Couldn't load the world: ${e.message ?? e}`;
      const retry = $("world-retry");
      retry.hidden = false;
      await new Promise(resolve => { retry.onclick = resolve; });
      retry.hidden = true;
    }
  }
  controls();
  minimap();
  on("design", () => { minimap(); wantTiles([cam.x, cam.z], true); });
  // Instance edits rebuild only the tiles they touched; one from elsewhere (the CLI, an agent) rebuilds round the view.
  on("answer", ({ command, answer }) => {
    if (answer?.tiles) refetch(answer.tiles);
    if (answer?.tiles || command === "undo" || command === "redo") place.changed();
  });
  on("status", d => {
    if (d.instancesRevision === instancesRevision) return;
    const first = instancesRevision === null;
    instancesRevision = d.instancesRevision;
    if (!first && !editing) { wantTiles([cam.x, cam.z], true); place.changed(); }
  });
}

export function initWorld() {
  loading = start();
  return {
    async show() {
      visible = true;
      await loading;
      previous = 0;
      requestAnimationFrame(frame);
      $("world-canvas").focus();
    },
    hide() { visible = false; keys.clear(); },
    async jump(x, y) { await loading; jump(x, y); },
    async ride(id) { await loading; ride(id); },
    async placing(model) { await loading; place.setPlacing(model); },
  };
}
