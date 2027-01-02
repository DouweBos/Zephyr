// The world the engine builds in the browser: Aeolia's design and the climbs fetched once, built by a few Web Workers
// (each holding its own copy of the world) so the main thread only applies finished tiles within its frame budget.
// The engine's stream (crates/web/src/stream.rs) decides which tiles the camera wants; this hands them to idle workers.

// Jobs each worker holds at once, so it never waits on a round trip between tiles.
const DEPTH = 2;

// The published level (spec/composites/world-tiles.md): its manifest once, pinned for this world, each file by hash
// through its pack (`tiles.packs`, beside `tiles.base` by default).
async function fetchTiles(tiles) {
  const manifest = await fetch(tiles.manifest).then(r => (r.ok ? r.json() : null), () => null);
  if (!manifest?.files?.["level.json"]) return null;
  const base = new URL(tiles.base, location.href).href;
  const packBase = new URL(tiles.packs ?? "../packs/", base).href;
  const text = await fetch(base + manifest.files["level.json"]).then(r => (r.ok ? r.text() : null), () => null);
  const packs = manifest.packs ?? {};
  return text ? { manifest: text, files: manifest.files, tileBase: base, packs, packBase, version: manifest.version } : null;
}

async function fetchDesign(base, useLevel, tiles) {
  const ok = r => { if (!r.ok) throw new Error(`${r.url}: ${r.status}`); return r; };
  // The baked level (design/level/, laid out by build.sh once baked) when served; the design builds the rest.
  const levelBase = new URL(base + "level/", location.href).href;
  const [design, climbNames, streamed] = await Promise.all([
    fetch(base + "aeolia.json").then(ok).then(r => r.text()),
    fetch(base + "climbs.json").then(ok).then(r => r.json()),
    useLevel && tiles ? fetchTiles(tiles) : null,
  ]);
  // Before anything is published, the level served beside the page, by path.
  const manifest = streamed || !useLevel ? null : await fetch(levelBase + "level.json").then(r => (r.ok ? r.text() : null), () => null);
  const level = streamed ?? (manifest ? { manifest, base: levelBase } : null);
  // Sorted by name, as the Mac reads its Climbs folder: the islands moor in that order.
  const climbs = await Promise.all(climbNames.sort().map(n => fetch(base + "climbs/" + n).then(ok).then(r => r.arrayBuffer()).then(b => new Uint8Array(b))));
  return { design, climbs, level };
}

export class World {
  // `base`: where aeolia.json, climbs.json (the climb files' names), climbs/ and level/ are served; `workers`: how many
  // builders; `useLevel: false` builds everything from the design, even with a level served; `tiles`: `{manifest,
  // base}`, where the published level's manifest and its files by hash are served, read in place of level/ once there.
  constructor({ base = "design/", workers, useLevel = true, tiles = null } = {}) {
    this.count = workers ?? Math.max(1, Math.min(4, (navigator.hardwareConcurrency || 4) - 2));
    this.workers = [];
    this.engine = null;
    this.error = null;
    this.timings = {};
    this.pendingRoutes = new Map();
    const t0 = performance.now();
    this.ready = fetchDesign(base, useLevel, tiles).then(({ design, climbs, level }) => {
      this.level = level !== null;
      this.manifestVersion = level?.version ?? null;
      this.timings.fetched = performance.now() - t0;
      return new Promise((resolve, reject) => {
        for (let k = 0; k < this.count; k++) {
          const worker = new Worker(new URL("worker.js", import.meta.url), { type: "module" });
          const entry = { worker, ready: false, inflight: 0 };
          worker.onmessage = ({ data }) => this.#answer(entry, data, resolve, reject);
          worker.onerror = e => { this.error = e.message; reject(new Error(e.message)); };
          worker.postMessage({ type: "init", design, climbs, level, lead: k === 0 });
          this.workers.push(entry);
        }
      });
    });
  }

  // Once the lead worker has built the world: the route library, `[{id, name, style}]`.
  get routes() { return this.ready.then(r => r.routes); }

  // Ride `engine` through this world: it applies the land cover and tiles from now on. Call after `engine.dress()`.
  async attach(engine) {
    const { sight } = await this.ready;
    this.engine = engine;
    engine.world_begin(sight);
    this.#post(this.workers[0], { type: "landCover" });
  }

  // A library route's JSON, built by the lead worker.
  async route(id) {
    await this.ready;
    return new Promise((resolve, reject) => {
      this.pendingRoutes.set(id, { resolve, reject });
      this.workers[0].worker.postMessage({ type: "route", id });
    });
  }

  // Each frame: the tiles the camera wants, handed to the least busy workers.
  frame() {
    if (!this.engine) return;
    const free = this.workers.reduce((n, w) => n + (w.ready ? Math.max(0, DEPTH - w.inflight) : 0), 0);
    if (free === 0) {
      this.engine.world_jobs(0);
      return;
    }
    const keys = this.engine.world_jobs(free);
    for (let k = 0; k < keys.length; k += 3) {
      const worker = this.workers.filter(w => w.ready).reduce((a, b) => (b.inflight < a.inflight ? b : a));
      this.#post(worker, { type: "tile", key: [keys[k], keys[k + 1], keys[k + 2]] });
    }
  }

  #post(entry, message) {
    entry.inflight++;
    entry.worker.postMessage(message);
  }

  #answer(entry, data, resolve, reject) {
    if (data.type === "ready") {
      entry.ready = true;
      if (data.routes) {
        this.timings.built = performance.now();
        this.timings.buildMs = data.ms;
        resolve({ sight: data.sight, routes: data.routes });
      }
    } else if (data.type === "built") {
      entry.inflight--;
      this.engine?.world_arrived(data.bytes);
    } else if (data.type === "route") {
      this.pendingRoutes.get(data.id)?.resolve(data.json);
      this.pendingRoutes.delete(data.id);
    } else if (data.type === "error") {
      this.error = data.message;
      if (data.job === "init") reject(new Error(data.message));
      else if (data.job === "route") { this.pendingRoutes.get(data.id)?.reject(new Error(data.message)); this.pendingRoutes.delete(data.id); }
      else if (data.job === "tile") { entry.inflight--; this.engine?.world_failed(...data.key, data.message); }
      else entry.inflight--;
    }
  }

  terminate() {
    for (const w of this.workers) w.worker.terminate();
  }
}
