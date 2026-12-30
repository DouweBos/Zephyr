import init, { RideEngine } from "./pkg/ride_web.js";

// ?recording=<url of a .zwl.gz>&webgl=1 (force the WebGL2 fallback)&orbit=1 (drag to look round the rider)
// &assets=<url of world/assets, default assets/> (assets=0: the app's own models)
// &ride=1 rides the recording's route once it has streamed in (ride/ride.js has the ride's own parameters)
const params = new URLSearchParams(location.search);
const status = document.getElementById("status");
const canvas = document.getElementById("view");

function fit() {
  const scale = Math.min(devicePixelRatio, 2);
  canvas.width = Math.round(canvas.clientWidth * scale);
  canvas.height = Math.round(canvas.clientHeight * scale);
}

window.step = "init";
await init();
window.step = "fit";
fit();
window.step = "create";
const engine = await RideEngine.create(canvas, params.get("webgl") === "1");
const backend = engine.backend() === "Gl" ? "WebGL2" : engine.backend() === "BrowserWebGpu" ? "WebGPU" : engine.backend();
window.engine = engine;
window.step = "running";

let frames = 0, last = performance.now(), fps = 0, previous = 0, ride = null;
if (params.has("ride")) document.body.classList.add("riding");
function frame(now) {
  const interval = previous ? now - previous : 0;
  previous = now;
  frames++;
  if (now - last > 1000) { fps = frames * 1000 / (now - last); frames = 0; last = now; }
  if (ride) ride.frame(interval, now);
  try { engine.render(interval); } catch (e) { console.warn(e); }
  status.textContent = `${backend} · ${engine.tiles()} tiles · ${fps.toFixed(0)} fps · ${Math.round(engine.render_scale() * 100)}%`;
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

// Zephyr World's trees, bodies and bikes, fetched before the stream so it streams in dressed.
const assetsUrl = params.get("assets") ?? "assets/";
if (assetsUrl !== "0") {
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

// The recording streams in: each decompressed chunk goes straight to the engine, which keeps only a partial message.
const url = params.get("recording") ?? "recordings/name-tags.zwl.gz";
const response = await fetch(url);
const total = Number(response.headers.get("content-length")) || 0;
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
if (params.has("ride")) {
  const { startRide } = await import("./ride/ride.js");
  ride = await startRide(engine, params);
}
document.title = `Ride engine · ${backend} · ready`;
console.log(`fed ${(fed / 1e6).toFixed(0)} MB on ${backend}`);
