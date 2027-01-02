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

// Packs lately unpacked, each id to a promise of its members' bytes by path (null when it couldn't be had); the
// browser's HTTP cache keeps the packs themselves.
const unpacked = new Map();
const KEPT_PACKS = 12;

function pack(id) {
  let members = unpacked.get(id);
  if (!members) {
    members = fetch(level.packBase + id)
      .then(async r => {
        if (!r.ok) return null;
        const raw = await new Response(r.body.pipeThrough(new DecompressionStream("gzip"))).arrayBuffer();
        const out = new Map();
        let at = 0;
        for (const [path, length] of level.packs[id]) {
          out.set(path, new Uint8Array(raw, at, length));
          at += length;
        }
        return at === raw.byteLength ? out : null;
      })
      .catch(() => null);
    unpacked.set(id, members);
    if (unpacked.size > KEPT_PACKS) unpacked.delete(unpacked.keys().next().value);
  }
  return members;
}

// A level file's bytes: from its pack when published in one, else alone; null when the server hasn't got it.
async function levelBytes(path) {
  const id = level?.packOf?.[path];
  const inPack = id ? (await pack(id))?.get(path) : null;
  if (inPack) return inPack.slice();
  const url = levelUrl(path);
  const r = url ? await fetch(url).catch(() => null) : null;
  return r?.ok ? new Uint8Array(await r.arrayBuffer()) : null;
}

// The level files a tile reads, fetched before it's built; a file the server hasn't got stands empty.
async function fetchLevelFiles(key) {
  if (!level) return;
  const paths = builder.level_files(...key);
  await Promise.all(paths.map(async path => builder.add_level_file(path, (await levelBytes(path)) ?? new Uint8Array())));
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
        level.packOf = Object.fromEntries(Object.entries(level.packs ?? {}).flatMap(([id, members]) => members.map(([path]) => [path, id])));
        // roads.json names the junctions' pieces the author picked.
        const roads = await levelBytes("roads.json");
        if (roads) builder.add_level_file("roads.json", roads);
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
