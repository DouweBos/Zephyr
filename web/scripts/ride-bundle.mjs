// Lays out what Zephyr Ride fetches in the browser as static files under /ride/<content hash>/: the engine's wasm
// (built by `sh ride-engine/web/build.sh`), its world workers and Bluetooth glue, Aeolia's design, the climbs, the
// baked level and the model files. None of it goes into the app's bundle; the ride streams what it needs.
// Usage: node scripts/ride-bundle.mjs [outDir]   (after `vite build`; outDir defaults to dist)
import { createHash } from "node:crypto";
import { copyFileSync, existsSync, mkdirSync, readdirSync, readFileSync, rmSync, statSync, writeFileSync } from "node:fs";
import { dirname, join, relative, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const repo = resolve(here, "../..");
const engineWeb = join(repo, "ride-engine/web");
const pkg = join(engineWeb, "pkg");
const resources = join(repo, "Packages/ZephyrKit/Sources/ZephyrKit/Resources");
const level = join(repo, "world/level/aeolia");
const assets = join(repo, "world/assets");

/** The engine page's modules the web app reuses as they are. */
const SCRIPTS = ["world/world.js", "world/worker.js", "ride/bluetooth.js", "ride/mock-ble.js"];

function walk(dir) {
  return readdirSync(dir, { withFileTypes: true }).flatMap((e) => (e.isDirectory() ? walk(join(dir, e.name)) : [join(dir, e.name)]));
}

export function engineBuilt() {
  return existsSync(join(pkg, "ride_web_bg.wasm")) && existsSync(join(pkg, "ride_web.js"));
}

/** The asset files the engine dresses the world with, asked of the engine itself. */
async function assetFiles() {
  const mod = await import(pathToFileURL(join(pkg, "ride_web.js")).href);
  mod.initSync({ module: readFileSync(join(pkg, "ride_web_bg.wasm")) });
  return mod.RideEngine.asset_files().filter((name) => existsSync(join(assets, name)));
}

/** Every file under the ride's root: its path there and either its source file or its text. */
export async function rideFiles() {
  const climbs = readdirSync(join(resources, "Climbs")).filter((n) => n.endsWith(".json")).sort();
  return [
    { path: "pkg/ride_web.js", source: join(pkg, "ride_web.js") },
    { path: "pkg/ride_web_bg.wasm", source: join(pkg, "ride_web_bg.wasm") },
    ...SCRIPTS.map((path) => ({ path, source: join(engineWeb, path) })),
    { path: "design/aeolia.json", source: join(resources, "Aeolia/aeolia.json") },
    { path: "design/climbs.json", text: JSON.stringify(climbs) },
    ...climbs.map((n) => ({ path: `design/climbs/${n}`, source: join(resources, "Climbs", n) })),
    ...walk(level).map((f) => ({ path: `design/level/${relative(level, f)}`, source: f })),
    ...(await assetFiles()).map((name) => ({ path: `assets/${name}`, source: join(assets, name) })),
  ];
}

/** Writes outDir/ride/<hash>/… and outDir/ride/manifest.json naming it; without the engine built, says so there. */
export async function bundle(outDir) {
  const root = join(outDir, "ride");
  rmSync(root, { recursive: true, force: true });
  mkdirSync(root, { recursive: true });
  if (!engineBuilt()) {
    writeFileSync(join(root, "manifest.json"), JSON.stringify({ engine: false }));
    console.warn("ride-bundle: no ride engine in ride-engine/web/pkg (run `npm run build:ride`); Zephyr Ride says so in this build");
    return null;
  }
  const files = await rideFiles();
  const hash = createHash("sha256");
  for (const f of files) hash.update(f.path).update("\0").update(f.text ?? readFileSync(f.source));
  const version = hash.digest("hex").slice(0, 12);
  let bytes = 0;
  for (const f of files) {
    const target = join(root, version, f.path);
    mkdirSync(dirname(target), { recursive: true });
    if (f.text !== undefined) writeFileSync(target, f.text);
    else copyFileSync(f.source, target);
    bytes += statSync(target).size;
  }
  writeFileSync(join(root, "manifest.json"), JSON.stringify({ engine: true, base: `/ride/${version}/` }));
  const wasm = statSync(join(pkg, "ride_web_bg.wasm")).size;
  console.log(`ride-bundle: ${files.length} files, ${(bytes / 1e6).toFixed(1)} MB under /ride/${version}/ (engine ${(wasm / 1e6).toFixed(1)} MB)`);
  return { version, files: files.length, bytes };
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? "").href) {
  await bundle(resolve(here, "..", process.argv[2] ?? "dist"));
}
