import { WorldManifest } from "@zephyr/api";
import { describe, expect, it } from "vitest";
import { gunzipSync } from "node:zlib";
import { manifests, packGroup, publish, rollback, sha256 } from "../src/worldTiles";
import { MemoryR2 } from "./fakes";
import { makeService } from "./helpers";

const bytes = (s: string) => new TextEncoder().encode(s);
const level = (entries: Record<string, string>) => new Map(Object.entries(entries).map(([p, s]) => [p, bytes(s)]));
const BAKE = level({ "level.json": '{"format":1}', "roads.json": "[]", "terrain/0_0.bin": "ground", "terrain/1_0.bin": "more ground" });
const NOW = new Date("2027-01-02T10:00:00Z");

function world() {
  const bucket = new MemoryR2();
  return { bucket, service: makeService({ WORLD: bucket as unknown as R2Bucket }) };
}

describe("world tiles", () => {
  it("serves a tile by its hash with long cache headers", async () => {
    const { bucket, service } = world();
    await publish(bucket, "aeolia", BAKE, NOW);
    const hash = await sha256(bytes("ground"));
    const tile = await service.call("GET", `/api/world/tiles/${hash}`);
    expect(tile.status).toBe(200);
    expect(new TextDecoder().decode(tile.bytes)).toBe("ground");
    expect(tile.headers.get("cache-control")).toBe("public, max-age=31536000, immutable");
    expect((await service.call("GET", `/api/world/tiles/${"0".repeat(64)}`)).status).toBe(404);
    expect((await service.call("GET", "/api/world/tiles/terrain_0_0")).status).toBe(400);
    // A tile costs no rate-limit write: one route asks for thousands.
    expect(service.kv.data.size).toBe(0);
  });

  it("answers the current manifest, or an earlier one by version", async () => {
    const { bucket, service } = world();
    expect((await service.call("GET", "/api/world/manifest")).status).toBe(404);
    await publish(bucket, "aeolia", BAKE, NOW);
    await publish(bucket, "aeolia", level({ ...Object.fromEntries([...BAKE].map(([p, b]) => [p, new TextDecoder().decode(b)])), "roads.json": "[1]" }), NOW);
    const current = await service.call("GET", "/api/world/manifest");
    expect(current.status).toBe(200);
    expect(current.headers.get("cache-control")).toBe("no-cache");
    const manifest = WorldManifest.parse(current.json);
    expect(manifest.version).toBe(2);
    expect(manifest.files["terrain/0_0.bin"]).toBe(await sha256(bytes("ground")));
    const again = await service.call("GET", "/api/world/manifest", { headers: { "if-none-match": current.headers.get("etag")! } });
    expect(again.status).toBe(304);
    const first = await service.call("GET", "/api/world/manifest?v=1");
    expect(first.json.version).toBe(1);
    expect(first.headers.get("cache-control")).toContain("immutable");
    expect((await service.call("GET", "/api/world/manifest?v=9")).status).toBe(404);
    expect((await service.call("GET", "/api/world/manifest?v=x")).status).toBe(400);
  });

  it("publishes only the changed tiles and writes the next manifest", async () => {
    const { bucket } = world();
    const first = await publish(bucket, "aeolia", BAKE, NOW);
    expect(first).toMatchObject({ version: 1, changed: true });
    expect(first.uploaded.sort()).toEqual([...BAKE.keys()].sort());
    expect(await publish(bucket, "aeolia", BAKE, NOW)).toEqual({ version: 1, uploaded: [], changed: false });
    const edited = new Map(BAKE);
    edited.set("terrain/1_0.bin", bytes("ground"));
    edited.set("terrain/2_0.bin", bytes("new ground"));
    const second = await publish(bucket, "aeolia", edited, NOW);
    // terrain/1_0.bin now holds bytes R2 already has, under terrain/0_0.bin's hash.
    expect(second).toEqual({ version: 2, uploaded: ["terrain/2_0.bin"], packed: [expect.any(String)], changed: true });
    expect(bucket.objects.get("current")).toBeDefined();
    expect(new TextDecoder().decode(bucket.objects.get("current")!.bytes)).toBe("2");
  });

  it("republishes a single fixed tile without touching the rest", async () => {
    const { bucket } = world();
    await publish(bucket, "aeolia", BAKE, NOW);
    const before = new Set(bucket.objects.keys());
    const fixed = new Map(BAKE);
    fixed.set("terrain/0_0.bin", bytes("fixed ground"));
    const result = await publish(bucket, "aeolia", fixed, NOW);
    expect(result.uploaded).toEqual(["terrain/0_0.bin"]);
    expect(result.packed).toHaveLength(1);
    const added = [...bucket.objects.keys()].filter((k) => !before.has(k)).sort();
    expect(added).toEqual(["manifests/2.json", `packs/${result.packed![0]}`, `tiles/${await sha256(bytes("fixed ground"))}`]);
    const [one, two] = [1, 2].map((v) => JSON.parse(new TextDecoder().decode(bucket.objects.get(`manifests/${v}.json`)!.bytes)).files);
    const differing = Object.keys(two).filter((p) => one[p] !== two[p]);
    expect(differing).toEqual(["terrain/0_0.bin"]);
  });

  it("packs each block and repacks only the fixed tile's", async () => {
    expect([packGroup("terrain/-1_7.bin"), packGroup("instances/3_-4.jsonl"), packGroup("roads.json")]).toEqual(["-1_1", "0_-1", "level"]);
    const { bucket, service } = world();
    const bake = new Map(BAKE);
    bake.set("cover/0_0.bin", bytes("cover"));
    bake.set("terrain/5_0.bin", bytes("far ground"));
    const first = await publish(bucket, "aeolia", bake, NOW);
    const one = WorldManifest.parse((await service.call("GET", "/api/world/manifest")).json);
    // The level-wide files, block 0_0 and block 1_0.
    expect(Object.values(one.packs!).map((m) => m.map(([p]) => p))).toEqual(
      expect.arrayContaining([["level.json", "roads.json"], ["cover/0_0.bin", "terrain/0_0.bin", "terrain/1_0.bin"], ["terrain/5_0.bin"]]),
    );
    expect(first.packed).toHaveLength(3);
    const [id, members] = Object.entries(one.packs!).find(([, m]) => m[0][0] === "cover/0_0.bin")!;
    const pack = await service.call("GET", `/api/world/packs/${id}`);
    expect(pack.status).toBe(200);
    expect(pack.headers.get("cache-control")).toBe("public, max-age=31536000, immutable");
    expect(new TextDecoder().decode(gunzipSync(pack.bytes))).toBe("coverground" + "more ground");
    expect(members.map(([, l]) => l)).toEqual([5, 6, 11]);
    expect((await service.call("GET", `/api/world/packs/${"0".repeat(64)}`)).status).toBe(404);
    // Fixing one tile repacks its block only; the level's and the far block's packs keep their ids.
    const fixed = new Map(bake);
    fixed.set("terrain/1_0.bin", bytes("fixed"));
    const second = await publish(bucket, "aeolia", fixed, NOW);
    expect(second.packed).toHaveLength(1);
    const two = WorldManifest.parse((await service.call("GET", "/api/world/manifest")).json);
    expect(Object.keys(two.packs!).filter((k) => !(k in one.packs!))).toEqual(second.packed);
  });

  it("rolls back to an earlier manifest and forward again", async () => {
    const { bucket, service } = world();
    await publish(bucket, "aeolia", BAKE, NOW);
    const bad = new Map(BAKE);
    bad.set("roads.json", bytes("broken"));
    await publish(bucket, "aeolia", bad, NOW);
    expect(await rollback(bucket)).toBe(1);
    expect((await service.call("GET", "/api/world/manifest")).json.version).toBe(1);
    // The bad manifest and its tile stay, so the maintainer can roll forward to it.
    expect((await service.call("GET", "/api/world/manifest?v=2")).status).toBe(200);
    expect(await rollback(bucket, 2)).toBe(2);
    expect((await service.call("GET", "/api/world/manifest")).json.version).toBe(2);
    await rollback(bucket, 1);
    // A fix after a rollback publishes past every version ever written.
    const fixed = new Map(BAKE);
    fixed.set("roads.json", bytes("fixed"));
    expect((await publish(bucket, "aeolia", fixed, NOW)).version).toBe(3);
    expect((await manifests(bucket)).map((m) => [m.version, m.current])).toEqual([[1, false], [2, false], [3, true]]);
    await expect(rollback(bucket, 7)).rejects.toThrow("There's no manifest 7");
  });
});
