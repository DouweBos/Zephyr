// The baked level served by hash under versioned manifests (spec/composites/world-tiles.md). R2 holds `tiles/<hash>`,
// `packs/<id>` (each 4 km block's files gzipped together), `manifests/<version>.json`, `current` (the version clients get) and `latest` (the highest published). Publishing
// and rollback run only from backend/scripts/world-publish.ts, never through a route.
import { WorldFileHash, WorldManifest } from "@zephyr/api";
import type { Ctx } from "./context";
import { HttpError } from "./http";

const HASH = /^[0-9a-f]{64}$/;
const IMMUTABLE = "public, max-age=31536000, immutable";

/** The part of an R2 bucket publishing needs, so the script can hand it the local or the real one. */
export interface WorldBucket {
  get(key: string): Promise<{ arrayBuffer(): Promise<ArrayBufferLike> } | null>;
  head(key: string): Promise<unknown | null>;
  put(key: string, value: ArrayBuffer | Uint8Array | string, options?: { httpMetadata?: { contentType?: string } }): Promise<unknown>;
}

const tileKey = (hash: string) => `tiles/${hash}`;
const packKey = (id: string) => `packs/${id}`;
/** Level tiles to a pack's block side; the engine's `level::packs` groups the same way. */
const BLOCK_TILES = 4;
const manifestKey = (version: number) => `manifests/${version}.json`;

export async function sha256(bytes: Uint8Array): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join("");
}

async function text(bucket: WorldBucket, key: string): Promise<string | undefined> {
  const object = await bucket.get(key);
  return object ? new TextDecoder().decode(new Uint8Array(await object.arrayBuffer())) : undefined;
}

async function number(bucket: WorldBucket, key: string): Promise<number | undefined> {
  const value = Number(await text(bucket, key));
  return Number.isInteger(value) && value > 0 ? value : undefined;
}

export const currentVersion = (bucket: WorldBucket) => number(bucket, "current");
export const latestVersion = (bucket: WorldBucket) => number(bucket, "latest");

export async function readManifest(bucket: WorldBucket, version: number): Promise<WorldManifest | undefined> {
  const body = await text(bucket, manifestKey(version));
  return body ? WorldManifest.parse(JSON.parse(body)) : undefined;
}

/** The pack a level path goes in: `level` for the level-wide files, `<bx>_<by>` for a tile's 4 km block. */
export function packGroup(filePath: string): string {
  const tile = /^[^/]+\/(-?\d+)_(-?\d+)\./.exec(filePath);
  if (!tile) return "level";
  return `${Math.floor(Number(tile[1]) / BLOCK_TILES)}_${Math.floor(Number(tile[2]) / BLOCK_TILES)}`;
}

/** Each pack's id (the SHA-256 of its members' hashes in order) to its members as path and length, in path order. */
export async function packsOf(files: Map<string, Uint8Array>, hashes: Record<string, string>): Promise<Record<string, [string, number][]>> {
  const groups = new Map<string, string[]>();
  for (const p of Object.keys(hashes).sort()) {
    const g = packGroup(p);
    groups.set(g, [...(groups.get(g) ?? []), p]);
  }
  const packs: Record<string, [string, number][]> = {};
  for (const members of [...groups.keys()].sort().map((g) => groups.get(g)!)) {
    const id = await sha256(new TextEncoder().encode(members.map((p) => hashes[p]).join("")));
    packs[id] = members.map((p) => [p, files.get(p)!.length]);
  }
  return packs;
}

/** A pack's bytes: its members' bytes concatenated, gzipped. */
export async function packBytes(members: Uint8Array[]): Promise<Uint8Array> {
  const all = new Uint8Array(members.reduce((n, m) => n + m.length, 0));
  members.reduce((at, m) => (all.set(m, at), at + m.length), 0);
  const stream = new Response(all).body!.pipeThrough(new CompressionStream("gzip"));
  return new Uint8Array(await new Response(stream).arrayBuffer());
}

export interface Published {
  /** The version now current; the same as before when nothing changed. */
  version: number;
  /** The paths whose bytes went up. */
  uploaded: string[];
  /** The packs that went up, by id. */
  packed?: string[];
  changed: boolean;
}

/**
 * Uploads the files R2 doesn't hold and writes the next manifest as current; a level identical to the current
 * manifest publishes nothing.
 */
export async function publish(bucket: WorldBucket, level: string, files: Map<string, Uint8Array>, now: Date): Promise<Published> {
  const hashes: Record<string, string> = {};
  for (const [path, bytes] of [...files].sort(([a], [b]) => a.localeCompare(b))) hashes[path] = await sha256(bytes);
  const [current, latest] = [await currentVersion(bucket), await latestVersion(bucket)];
  const packs = await packsOf(files, hashes);
  const live = current ? await readManifest(bucket, current) : undefined;
  if (live && live.level === level && sameFiles(live.files, hashes) && samePacks(live.packs, packs)) return { version: current!, uploaded: [], changed: false };
  const newest = latest && latest !== current ? await readManifest(bucket, latest) : undefined;
  const known = new Set([...Object.values(live?.files ?? {}), ...Object.values(newest?.files ?? {})]);
  const uploaded: string[] = [];
  const sent = new Set<string>();
  for (const [path, hash] of Object.entries(hashes)) {
    if (known.has(hash) || sent.has(hash) || (await bucket.head(tileKey(hash)))) continue;
    await bucket.put(tileKey(hash), files.get(path)!, { httpMetadata: { contentType: "application/octet-stream" } });
    sent.add(hash);
    uploaded.push(path);
  }
  const knownPacks = new Set([...Object.keys(live?.packs ?? {}), ...Object.keys(newest?.packs ?? {})]);
  const packed: string[] = [];
  for (const [id, members] of Object.entries(packs)) {
    if (knownPacks.has(id) || (await bucket.head(packKey(id)))) continue;
    await bucket.put(packKey(id), await packBytes(members.map(([p]) => files.get(p)!)), { httpMetadata: { contentType: "application/octet-stream" } });
    packed.push(id);
  }
  const version = Math.max(latest ?? 0, current ?? 0) + 1;
  const manifest: WorldManifest = { version, level, publishedAt: now.toISOString(), files: hashes, packs };
  await bucket.put(manifestKey(version), JSON.stringify(manifest), { httpMetadata: { contentType: "application/json" } });
  await bucket.put("latest", String(version));
  await bucket.put("current", String(version));
  return { version, uploaded, packed, changed: true };
}

function samePacks(a: Record<string, unknown> | undefined, b: Record<string, unknown>): boolean {
  const keys = Object.keys(a ?? {});
  return keys.length === Object.keys(b).length && keys.every((k) => k in b);
}

function sameFiles(a: Record<string, string>, b: Record<string, string>): boolean {
  const keys = Object.keys(a);
  return keys.length === Object.keys(b).length && keys.every((k) => a[k] === b[k]);
}

/** Makes `to` current (by default the version before the current one); rolling forward is a rollback to a later one. */
export async function rollback(bucket: WorldBucket, to?: number): Promise<number> {
  const current = await currentVersion(bucket);
  const target = to ?? (current ? current - 1 : undefined);
  if (!target || target < 1) throw new Error("There's no earlier manifest to roll back to");
  if (!(await readManifest(bucket, target))) throw new Error(`There's no manifest ${target}`);
  await bucket.put("current", String(target));
  return target;
}

/** Every published manifest, oldest first, with which one is current. */
export async function manifests(bucket: WorldBucket): Promise<{ version: number; publishedAt: string; files: number; current: boolean }[]> {
  const [current, latest] = [await currentVersion(bucket), (await latestVersion(bucket)) ?? 0];
  const out = [];
  for (let v = 1; v <= latest; v++) {
    const m = await readManifest(bucket, v);
    if (m) out.push({ version: v, publishedAt: m.publishedAt, files: Object.keys(m.files).length, current: v === current });
  }
  return out;
}

function world(ctx: Ctx): R2Bucket {
  if (!ctx.env.WORLD) throw new HttpError("not_found", "No world is published");
  return ctx.env.WORLD;
}

/** `GET /api/world/manifest[?v=<n>]`: the current manifest, checked every time, or a given one, immutable. */
export async function getWorldManifest(ctx: Ctx): Promise<Response> {
  const bucket = world(ctx);
  const asked = ctx.url.searchParams.get("v");
  const version = asked === null ? await currentVersion(bucket) : Number(asked);
  if (asked !== null && !(Number.isInteger(version) && version! > 0)) throw new HttpError("bad_request", "v is a manifest version");
  if (!version) throw new HttpError("not_found", "No world is published");
  const object = await bucket.get(manifestKey(version));
  if (!object) throw new HttpError("not_found", `There's no manifest ${version}`);
  const etag = `"v${version}"`;
  const headers = { etag, "cache-control": asked === null ? "no-cache" : IMMUTABLE };
  if (ctx.request.headers.get("if-none-match") === etag) return new Response(null, { status: 304, headers });
  return new Response(await object.arrayBuffer(), { headers: { ...headers, "content-type": "application/json" } });
}

/** `GET /api/world/tiles/<hash>`: a level file by the SHA-256 of its bytes, immutable, from the edge cache when it's there. */
export const getWorldTile = (ctx: Ctx) => immutable(ctx, tileKey, "tile");

/** `GET /api/world/packs/<id>`: a pack of files by its id, the same way. */
export const getWorldPack = (ctx: Ctx) => immutable(ctx, packKey, "pack");

async function immutable(ctx: Ctx, key: (hash: string) => string, what: string): Promise<Response> {
  const hash = ctx.params[0] ?? "";
  if (!HASH.test(hash) || !WorldFileHash.safeParse(hash).success) throw new HttpError("bad_request", `A ${what} is asked for by its SHA-256, 64 hex digits`);
  const cache = typeof caches === "undefined" ? undefined : (caches as unknown as { default: Cache }).default;
  const hit = await cache?.match(ctx.request);
  if (hit) return hit;
  const object = await world(ctx).get(key(hash));
  if (!object) throw new HttpError("not_found", `No such ${what}`);
  const response = new Response(await object.arrayBuffer(), {
    headers: { "content-type": "application/octet-stream", "cache-control": IMMUTABLE, etag: `"${hash}"` },
  });
  if (cache) ctx.waitUntil(cache.put(ctx.request, response.clone()));
  return response;
}
