// Publishes a baked level to the world's R2 bucket as tiles by hash and a new manifest, rolls back to an earlier
// manifest, or lists them (spec/composites/world-tiles.md). `--local` (the default) writes the R2 `npm run
// dev:backend` serves; `--remote` writes the real bucket through wrangler and is only ever run by the maintainer.
//
//   npm run world:publish -w backend -- ../world/level/aeolia [--remote] [--dry-run]
//   npm run world:rollback -w backend -- [--to <version>] [--remote]
//   npm run world:manifests -w backend -- [--remote]
import { execFile } from "node:child_process";
import { mkdtemp, readdir, readFile, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import path from "node:path";
import { promisify } from "node:util";
import { manifests, publish, rollback, sha256, type WorldBucket } from "../src/worldTiles";

const run = promisify(execFile);
const BUCKET = "zephyr-world";
const backend = path.resolve(import.meta.dirname, "..");

async function levelFiles(root: string): Promise<Map<string, Uint8Array>> {
  const files = new Map<string, Uint8Array>();
  for (const entry of await readdir(root, { recursive: true, withFileTypes: true })) {
    if (!entry.isFile() || entry.name.startsWith(".")) continue;
    const full = path.join(entry.parentPath, entry.name);
    files.set(path.relative(root, full).split(path.sep).join("/"), new Uint8Array(await readFile(full)));
  }
  if (!files.has("level.json")) throw new Error(`${root} isn't a baked level: it has no level.json`);
  return files;
}

/** The real bucket through wrangler; it can't ask whether a tile is there, so anything not in a manifest goes up. */
async function remoteBucket(): Promise<{ bucket: WorldBucket; close(): Promise<void> }> {
  const scratch = await mkdtemp(path.join(tmpdir(), "world-publish-"));
  const wrangler = (args: string[]) => run("npx", ["wrangler", "r2", "object", ...args, "--remote"], { cwd: backend, maxBuffer: 64 << 20, encoding: "buffer" });
  let n = 0;
  const bucket: WorldBucket = {
    async get(key) {
      try {
        const { stdout } = await wrangler(["get", `${BUCKET}/${key}`, "--pipe"]);
        return { arrayBuffer: async () => stdout.buffer.slice(stdout.byteOffset, stdout.byteOffset + stdout.byteLength) };
      } catch {
        return null;
      }
    },
    async head() {
      return null;
    },
    async put(key, value, options) {
      const file = path.join(scratch, String(n++));
      await writeFile(file, typeof value === "string" ? value : new Uint8Array(value));
      const type = options?.httpMetadata?.contentType;
      await wrangler(["put", `${BUCKET}/${key}`, `--file=${file}`, ...(type ? [`--content-type=${type}`] : [])]);
      await rm(file);
    },
  };
  return { bucket, close: () => rm(scratch, { recursive: true, force: true }) };
}

/** The R2 that `wrangler dev` keeps under backend/.wrangler/state. */
async function localBucket(): Promise<{ bucket: WorldBucket; close(): Promise<void> }> {
  const { getPlatformProxy } = await import("wrangler");
  const proxy = await getPlatformProxy<{ WORLD: R2Bucket }>({ configPath: path.join(backend, "wrangler.toml"), persist: true });
  return { bucket: proxy.env.WORLD as unknown as WorldBucket, close: () => proxy.dispose() };
}

/** A bucket that only records what would go up. */
function dryRun(inner: WorldBucket): WorldBucket {
  return { get: (k) => inner.get(k), head: (k) => inner.head(k), put: async () => undefined };
}

async function main() {
  const args = process.argv.slice(2);
  const [command, ...rest] = args;
  const flag = (name: string) => rest.includes(name);
  const option = (name: string) => {
    const i = rest.indexOf(name);
    return i >= 0 ? rest[i + 1] : undefined;
  };
  const { bucket: real, close } = flag("--remote") ? await remoteBucket() : await localBucket();
  const bucket = flag("--dry-run") ? dryRun(real) : real;
  const where = flag("--remote") ? "the real bucket" : "the local bucket";
  try {
    if (command === "publish") {
      const root = rest.find((a) => !a.startsWith("--"));
      if (!root) throw new Error("publish <level folder>");
      const files = await levelFiles(path.resolve(root));
      const result = await publish(bucket, path.basename(path.resolve(root)), files, new Date());
      if (!result.changed) console.log(`Nothing changed: manifest ${result.version} is current in ${where}`);
      else console.log(`${flag("--dry-run") ? "Would publish" : "Published"} manifest ${result.version} to ${where}: ${result.uploaded.length} of ${files.size} files and ${result.packed?.length ?? 0} packs uploaded`);
      for (const p of result.uploaded.slice(0, 20)) console.log(`  ${p} ${await sha256(files.get(p)!)}`);
      if (result.uploaded.length > 20) console.log(`  and ${result.uploaded.length - 20} more`);
    } else if (command === "rollback") {
      const to = option("--to");
      console.log(`Manifest ${await rollback(bucket, to ? Number(to) : undefined)} is current in ${where}`);
    } else if (command === "manifests") {
      for (const m of await manifests(bucket)) console.log(`${m.current ? "*" : " "} ${m.version}  ${m.publishedAt}  ${m.files} files`);
    } else {
      throw new Error("world-publish publish <level folder> | rollback [--to <version>] | manifests, with --local (default) or --remote");
    }
  } finally {
    await close();
  }
}

main().catch((error) => {
  console.error(error instanceof Error ? error.message : error);
  process.exit(1);
});
