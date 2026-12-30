import init, { RideEngine } from "./pkg/ride_web.js";
import { World } from "./world/world.js";

// ?ride=<route id> rides that route of the world crate's library (?ride=1: polder-loop) over a world built here from
// Aeolia's design; with neither ride nor recording, the route picker. &km=<n> starts that far along.
// ?recording=<url of a .zwl.gz> views a recording instead, &orbit=1 to drag round its rider.
// &webgl=1 forces the WebGL2 fallback; &assets=<url of world/assets, default assets/>; &design=<url, default design/>;
// &workers=<n> world builders (default: cores less two, one to four).
const params = new URLSearchParams(location.search);
const status = document.getElementById("status");
const canvas = document.getElementById("view");
const recording = params.get("recording");
const timings = {};
const mark = name => { timings[name] = Math.round(performance.now()); };

function fit() {
  const scale = Math.min(devicePixelRatio, 2);
  canvas.width = Math.round(canvas.clientWidth * scale);
  canvas.height = Math.round(canvas.clientHeight * scale);
}

// The world's workers start at once, building while the engine and its assets load.
const world = recording ? null : new World({ base: params.get("design") ?? "design/", workers: params.has("workers") ? Number(params.get("workers")) : undefined, useLevel: params.get("world") !== "design" });
window.world = world;

window.step = "init";
await init();
window.step = "fit";
fit();
window.step = "create";
const engine = await RideEngine.create(canvas, params.get("webgl") === "1");
const backend = engine.backend() === "Gl" ? "WebGL2" : engine.backend() === "BrowserWebGpu" ? "WebGPU" : engine.backend();
window.engine = engine;
window.timings = timings;
window.step = "running";
mark("engine");

const loading = Object.assign(document.createElement("div"), { className: "loading", innerHTML: `<div class="text">Loading</div><div class="bar"><i></i></div>` });
loading.hidden = true;
document.body.append(loading);
const showLoading = (text, share) => {
  loading.hidden = false;
  loading.querySelector(".text").textContent = text;
  loading.querySelector("i").style.width = `${Math.round(share * 100)}%`;
};

let frames = 0, last = performance.now(), fps = 0, previous = 0, ride = null;
if (params.has("ride")) document.body.classList.add("riding");
function frame(now) {
  const interval = previous ? now - previous : 0;
  previous = now;
  frames++;
  if (now - last > 1000) { fps = frames * 1000 / (now - last); frames = 0; last = now; }
  if (ride) ride.frame(interval, now);
  world?.frame();
  try { engine.render(interval); } catch (e) { console.warn(e); }
  if (ride && !ride.ready) showLoading(world?.error ? `The world couldn't be built: ${world.error}` : "Building the world", engine.world_progress());
  status.textContent = `${backend} · ${engine.tiles()} tiles · ${fps.toFixed(0)} fps · ${Math.round(engine.render_scale() * 100)}%`;
  window.fps = fps;
  requestAnimationFrame(frame);
}

addEventListener("resize", () => { fit(); engine.resize(canvas.width, canvas.height); });

if (params.get("orbit") === "1") {
  let yaw = 0, pitch = 0.25, distance = 9, drag = null;
  const apply = () => engine.orbit(yaw, pitch, distance);
  canvas.addEventListener("pointerdown", e => { drag = [e.clientX, e.clientY]; canvas.setPointerCapture(e.pointerId); });
  canvas.addEventListener("pointerup", () => drag = null);
  canvas.addEventListener("pointermove", e => {
    if (!drag) return;
    yaw -= (e.clientX - drag[0]) * 0.005;
    pitch = Math.max(-0.1, Math.min(1.4, pitch + (e.clientY - drag[1]) * 0.005));
    drag = [e.clientX, e.clientY];
    apply();
  });
  canvas.addEventListener("wheel", e => { distance = Math.max(2, Math.min(400, distance * Math.exp(e.deltaY * 0.001))); apply(); });
  window.orbitApply = apply;
}

requestAnimationFrame(frame);

// Zephyr World's trees, bodies, bikes and modelled scenery, loaded before any world arrives so it comes in dressed.
async function dress() {
  const assetsUrl = params.get("assets") ?? "assets/";
  if (assetsUrl === "0") return;
  const files = RideEngine.asset_files();
  const loaded = await Promise.all(files.map(async name => {
    const r = await fetch(assetsUrl + name);
    return r.ok ? [name, new Uint8Array(await r.arrayBuffer())] : null;
  }));
  let count = 0;
  for (const item of loaded) if (item) { engine.load_asset(item[0], item[1]); count++; }
  if (count > 0) engine.dress();
  console.log(`dressed with ${count} of ${files.length} asset files`);
}

// A recording streams in: each decompressed chunk goes straight to the engine, which keeps only a partial message.
async function view(url) {
  const response = await fetch(url);
  let body = response.body;
  if (url.endsWith(".gz")) body = body.pipeThrough(new DecompressionStream("gzip"));
  const reader = body.getReader();
  let fed = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    engine.feed(value);
    fed += value.length;
  }
  if (window.orbitApply) window.orbitApply();
  console.log(`fed ${(fed / 1e6).toFixed(0)} MB on ${backend}`);
}

if (recording) {
  await dress();
  await view(recording);
  document.title = `Ride engine · ${backend} · ready`;
} else {
  const { Picker } = await import("./ride/picker.js");
  const { startRide, routeId } = await import("./ride/ride.js");
  const id = params.has("ride") ? routeId(params) : null;
  if (id) showLoading("Building the world", 0);
  const [, routes] = await Promise.all([dress(), world.routes]);
  mark("dressed and world built");
  const picker = new Picker(routes, { current: id, params, closable: !!id });
  if (!id) {
    loading.hidden = true;
    picker.show();
    document.title = `Ride engine · ${backend} · pick a route`;
  } else {
    await world.attach(engine);
    const routeJson = await world.route(id);
    mark("route");
    ride = await startRide(engine, params, {
      routeJson,
      onRoute: () => picker.toggle(),
      onReady: () => {
        mark("ready");
        loading.hidden = true;
        document.title = `Ride engine · ${backend} · ready`;
        console.log(`ready on ${backend} in ${timings.ready} ms (world built in ${Math.round(world.timings.buildMs)} ms by ${world.count} workers; ${JSON.stringify(timings)})`);
      },
    });
  }
}
