// The Ride engine in WebAssembly, shared by the World and Models views: one engine per canvas.
import init, { RideEngine } from "/pkg/ride_web.js";

let ready = null;
const webgl = new URLSearchParams(location.search).get("webgl") === "1";

export function fit(canvas) {
  const scale = Math.min(devicePixelRatio, 2);
  canvas.width = Math.max(1, Math.round(canvas.clientWidth * scale));
  canvas.height = Math.max(1, Math.round(canvas.clientHeight * scale));
}

// An engine drawing into `canvas`; `dress` loads Zephyr World's trees, bodies and bikes first.
export async function createEngine(canvas, { dress = false } = {}) {
  ready ??= init();
  await ready;
  fit(canvas);
  const engine = await RideEngine.create(canvas, webgl);
  if (dress) {
    const files = RideEngine.asset_files();
    const loaded = await Promise.all(files.map(async name => {
      const r = await fetch(`/assets/${name}`);
      return r.ok ? [name, new Uint8Array(await r.arrayBuffer())] : null;
    }));
    let count = 0;
    for (const item of loaded) if (item) { engine.load_asset(item[0], item[1]); count++; }
    if (count) engine.dress();
  }
  new ResizeObserver(() => { fit(canvas); engine.resize(canvas.width, canvas.height); }).observe(canvas);
  return engine;
}

export function backendName(engine) {
  const b = engine.backend();
  return b === "Gl" ? "WebGL2" : b === "BrowserWebGpu" ? "WebGPU" : b;
}

// Feeds a response's body to the engine as it arrives; `onChunk` sees each piece too.
export async function feed(engine, response, onChunk) {
  if (!response.ok) throw new Error(`${response.status} ${await response.text()}`);
  const reader = response.body.getReader();
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    engine.feed(value);
    onChunk?.(value);
  }
}
