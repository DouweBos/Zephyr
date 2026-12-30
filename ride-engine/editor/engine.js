// The Ride engine in WebAssembly, shared by the World and Models views: one engine per canvas.
import init, { RideEngine } from "/pkg/ride_web.js";
import { MessageFramer } from "./linkstream.js";

let ready = null;
const webgl = new URLSearchParams(location.search).get("webgl") === "1";
const sleep = ms => new Promise(r => setTimeout(r, ms));

export function fit(canvas) {
  const scale = Math.min(devicePixelRatio, 2);
  canvas.width = Math.max(1, Math.round(canvas.clientWidth * scale));
  canvas.height = Math.max(1, Math.round(canvas.clientHeight * scale));
}

// A fetch that tries again on a dropped connection or a server error, and fails naming the request.
export async function fetchRetry(url, init, tries = 3) {
  for (let attempt = 1; ; attempt++) {
    try {
      const r = await fetch(url, init);
      if (r.status < 500 || attempt >= tries) return r;
    } catch (e) {
      if (attempt >= tries) throw new Error(`${url.split("?")[0]}: ${e.message ?? e}`);
    }
    await sleep(250 * 2 ** attempt);
  }
}

// The browser's GPU through the engine; fails only when neither WebGPU nor WebGL2 draws here.
export async function createEngine(canvas) {
  ready ??= init();
  await ready;
  fit(canvas);
  const engine = await RideEngine.create(canvas, webgl);
  new ResizeObserver(() => { fit(canvas); engine.resize(canvas.width, canvas.height); }).observe(canvas);
  return engine;
}

// Loads Zephyr World's trees, bodies, bikes and model files into `engine`, a few at a time (hundreds of requests at
// once can fail in an embedded browser). A file that won't load is left out. Answers the files that didn't load.
export async function dress(engine, progress) {
  const files = RideEngine.asset_files();
  const failed = [];
  let next = 0, done = 0, loaded = 0;
  const worker = async () => {
    while (next < files.length) {
      const name = files[next++];
      try {
        const r = await fetchRetry(`/assets/${name}`);
        if (r.ok) { engine.load_asset(name, new Uint8Array(await r.arrayBuffer())); loaded++; }
        else if (r.status !== 404) failed.push(`${name} (${r.status})`);
      } catch (e) {
        failed.push(`${name} (${e.message})`);
      }
      progress?.(++done, files.length);
    }
  };
  await Promise.all(Array.from({ length: 6 }, worker));
  if (loaded) engine.dress();
  if (failed.length) console.warn("assets that didn't load", failed);
  return failed;
}

export function backendName(engine) {
  const b = engine.backend();
  return b === "Gl" ? "WebGL2" : b === "BrowserWebGpu" ? "WebGPU" : b;
}

// Feeds a response's body to the engine as it arrives, whole messages only; `onChunk` sees each piece fed too.
// Throws, naming the request, when the response failed or was cut short.
export async function feed(engine, response, onChunk, what = response.url) {
  if (!response.ok) throw new Error(`${what}: ${response.status} ${await response.text()}`);
  const reader = response.body.getReader();
  const framer = new MessageFramer();
  for (;;) {
    let step;
    try { step = await reader.read(); } catch (e) { throw new Error(`${what} was cut short (${e.message ?? e})`); }
    if (step.done) break;
    for (const piece of framer.push(step.value)) {
      engine.feed(piece);
      onChunk?.(piece);
    }
  }
  if (framer.partial) throw new Error(`${what} was cut short`);
}
