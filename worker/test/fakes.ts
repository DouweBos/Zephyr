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

  async put(key: string, value: ArrayBuffer, opts?: { httpMetadata?: { contentType?: string } }) {
    this.objects.set(key, { bytes: new Uint8Array(value), contentType: opts?.httpMetadata?.contentType });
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

  async delete(key: string) {
    this.objects.delete(key);
  }
}
