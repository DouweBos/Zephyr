import type { Env } from "../src/env";
import { RiderLock } from "../src/riderLock";

// In-memory stand-ins for the KV and R2 bindings, covering only the calls the worker makes.

export class MemoryKV {
  readonly data = new Map<string, { value: string; ttl?: number }>();

  async get(key: string, type?: "text" | "json") {
    const hit = this.data.get(key);
    if (!hit) return null;
    return type === "json" ? JSON.parse(hit.value) : hit.value;
  }

  async put(key: string, value: string, opts?: { expirationTtl?: number }) {
    this.data.set(key, { value, ttl: opts?.expirationTtl });
  }

  async delete(key: string) {
    this.data.delete(key);
  }
}

export class MemoryR2 {
  readonly objects = new Map<string, { bytes: Uint8Array; contentType?: string }>();

  async put(key: string, value: ArrayBuffer | Uint8Array | string, opts?: { httpMetadata?: { contentType?: string } }) {
    const bytes = typeof value === "string" ? new TextEncoder().encode(value) : new Uint8Array(value instanceof Uint8Array ? value.slice() : value);
    this.objects.set(key, { bytes, contentType: opts?.httpMetadata?.contentType });
    return { key };
  }

  async get(key: string) {
    const obj = this.objects.get(key);
    if (!obj) return null;
    const bytes = obj.bytes;
    return {
      key,
      body: new Blob([bytes]).stream(),
      size: bytes.length,
      arrayBuffer: async () => bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength),
    };
  }

  async head(key: string) {
    const obj = this.objects.get(key);
    return obj ? { key, size: obj.bytes.length } : null;
  }

  async delete(key: string) {
    this.objects.delete(key);
  }
}

/** The RIDER_LOCK namespace in memory: one RiderLock per rider, as Cloudflare keeps one per id. */
export function riderLocks(env: Env): DurableObjectNamespace & { instances: Map<string, RiderLock> } {
  const instances = new Map<string, RiderLock>();
  return {
    instances,
    idFromName: (name: string) => name,
    get(id: string) {
      let lock = instances.get(id);
      if (!lock) {
        lock = new RiderLock({} as DurableObjectState, env);
        instances.set(id, lock);
      }
      const target = lock;
      return { fetch: (input: string, init?: RequestInit) => target.fetch(new Request(input, init)) };
    },
  } as unknown as DurableObjectNamespace & { instances: Map<string, RiderLock> };
}
