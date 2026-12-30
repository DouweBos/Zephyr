// A world builder in a Web Worker: Aeolia from its design and climbs, then whatever the main thread asks for (the
// route library, a route, the land cover, tiles), one job at a time, each answered as WorldLink bytes it transfers.
import init, { WorldBuilder } from "../pkg/ride_web.js";

const loaded = init();
let builder = null;

function built(type, bytes, extra = {}) {
  postMessage({ type, bytes, ...extra }, [bytes.buffer]);
}

onmessage = async ({ data }) => {
  await loaded;
  try {
    if (data.type === "init") {
      const started = performance.now();
      builder = new WorldBuilder(data.design, data.climbs, data.islands ?? []);
      postMessage({ type: "ready", far: builder.far_tiles(), routes: data.lead ? builder.routes() : null, ms: performance.now() - started });
    } else if (data.type === "route") {
      postMessage({ type: "route", id: data.id, json: builder.route_json(data.id) });
    } else if (data.type === "landCover") {
      built("built", builder.land_cover());
    } else if (data.type === "tile") {
      built("built", builder.tile(...data.key), { key: data.key });
    }
  } catch (e) {
    postMessage({ type: "error", job: data.type, key: data.key, id: data.id, message: String(e?.message ?? e) });
  }
};
