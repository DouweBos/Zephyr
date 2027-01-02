// A world builder in a Web Worker: Aeolia from its design and climbs (and its baked level, when served), then whatever
// the main thread asks for (the route library, a route, the land cover, tiles), one job at a time, each answered as
// WorldLink bytes it transfers.
import init, { WorldBuilder } from "../pkg/ride_web.js";

const loaded = init();
let builder = null;
let level = null;

// Where a level file is served: by its hash through the pinned manifest when published, else by path; null for a
// file the published level hasn't got.
function levelUrl(path) {
  if (!level) return null;
  if (!level.files) return level.base + path;
  const hash = level.files[path];
  return hash ? level.tileBase + hash : null;
}

// The level files a tile reads, fetched before it's built; a file the server hasn't got stands empty.
async function fetchLevelFiles(key) {
  if (!level) return;
  const paths = builder.level_files(...key);
  await Promise.all(paths.map(async path => {
    const url = levelUrl(path);
    const r = url ? await fetch(url) : null;
    builder.add_level_file(path, r?.ok ? new Uint8Array(await r.arrayBuffer()) : new Uint8Array());
  }));
}

function built(type, bytes, extra = {}) {
  postMessage({ type, bytes, ...extra }, [bytes.buffer]);
}

onmessage = async ({ data }) => {
  await loaded;
  try {
    if (data.type === "init") {
      const started = performance.now();
      builder = new WorldBuilder(data.design, data.climbs, data.islands ?? []);
      if (data.level) {
        builder.use_level(data.level.manifest);
        level = data.level;
        // roads.json names the junctions' pieces the author picked.
        const url = levelUrl("roads.json");
        const roads = url ? await fetch(url).then(r => (r.ok ? r.arrayBuffer() : null), () => null) : null;
        if (roads) builder.add_level_file("roads.json", new Uint8Array(roads));
      }
      postMessage({ type: "ready", sight: builder.sight(), routes: data.lead ? builder.routes() : null, ms: performance.now() - started });
    } else if (data.type === "route") {
      postMessage({ type: "route", id: data.id, json: builder.route_json(data.id) });
    } else if (data.type === "landCover") {
      built("built", builder.land_cover());
    } else if (data.type === "tile") {
      await fetchLevelFiles(data.key);
      built("built", builder.tile(...data.key), { key: data.key });
    }
  } catch (e) {
    postMessage({ type: "error", job: data.type, key: data.key, id: data.id, message: String(e?.message ?? e) });
  }
};
