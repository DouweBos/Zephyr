// Just enough of the Workers runtime for the planning routes inside JavaScriptCore, which has no fetch API, URL,
// text codecs, crypto or console. Installed before anything else in the mock bundle runs.
/* eslint-disable @typescript-eslint/no-explicit-any */
const g = globalThis as any;

function utf8Encode(s: string): Uint8Array {
  const u = unescape(encodeURIComponent(s));
  const out = new Uint8Array(u.length);
  for (let i = 0; i < u.length; i++) out[i] = u.charCodeAt(i);
  return out;
}

function utf8Decode(input: ArrayBuffer | ArrayBufferView | undefined): string {
  if (!input) return "";
  const bytes = input instanceof Uint8Array ? input : ArrayBuffer.isView(input) ? new Uint8Array(input.buffer, input.byteOffset, input.byteLength) : new Uint8Array(input);
  let s = "";
  for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  return decodeURIComponent(escape(s));
}

class TextEncoderShim {
  encode(s = ""): Uint8Array {
    return utf8Encode(s);
  }
}

class TextDecoderShim {
  decode(b?: ArrayBuffer | ArrayBufferView): string {
    return utf8Decode(b);
  }
}

class HeadersShim {
  private map = new Map<string, string>();
  constructor(init?: Record<string, string> | HeadersShim) {
    if (init instanceof HeadersShim) init.forEach((v, k) => this.set(k, v));
    else if (init) for (const [k, v] of Object.entries(init)) this.set(k, v);
  }
  get(k: string) {
    return this.map.get(k.toLowerCase()) ?? null;
  }
  set(k: string, v: string) {
    this.map.set(k.toLowerCase(), String(v));
  }
  has(k: string) {
    return this.map.has(k.toLowerCase());
  }
  delete(k: string) {
    this.map.delete(k.toLowerCase());
  }
  forEach(fn: (v: string, k: string) => void) {
    this.map.forEach(fn);
  }
}

type Body = string | ArrayBuffer | ArrayBufferView | null | undefined;

function bodyBytes(body: Body): Uint8Array {
  if (body == null) return new Uint8Array(0);
  if (typeof body === "string") return utf8Encode(body);
  if (body instanceof ArrayBuffer) return new Uint8Array(body);
  return new Uint8Array(body.buffer, body.byteOffset, body.byteLength);
}

class BodyShim {
  protected bytes: Uint8Array;
  constructor(body: Body) {
    this.bytes = bodyBytes(body);
  }
  async arrayBuffer() {
    return this.bytes.slice().buffer;
  }
  async text() {
    return utf8Decode(this.bytes);
  }
  async json() {
    return JSON.parse(utf8Decode(this.bytes));
  }
}

class ResponseShim extends BodyShim {
  readonly status: number;
  readonly headers: HeadersShim;
  constructor(body?: Body, init: { status?: number; headers?: Record<string, string> } = {}) {
    super(body);
    this.status = init.status ?? 200;
    this.headers = new HeadersShim(init.headers);
  }
  get ok() {
    return this.status >= 200 && this.status < 300;
  }
}

class RequestShim extends BodyShim {
  readonly url: string;
  readonly method: string;
  readonly headers: HeadersShim;
  constructor(url: string, init: { method?: string; headers?: Record<string, string>; body?: Body } = {}) {
    super(init.body);
    this.url = url;
    this.method = init.method ?? "GET";
    this.headers = new HeadersShim(init.headers);
  }
}

class URLSearchParamsShim {
  private pairs: [string, string][] = [];
  constructor(init?: string | Record<string, string>) {
    if (typeof init === "string") {
      for (const part of init.replace(/^\?/, "").split("&")) {
        if (!part) continue;
        const [k, v = ""] = part.split("=");
        this.pairs.push([decodeURIComponent(k.replace(/\+/g, " ")), decodeURIComponent(v.replace(/\+/g, " "))]);
      }
    } else if (init) {
      for (const [k, v] of Object.entries(init)) this.pairs.push([k, String(v)]);
    }
  }
  get(k: string) {
    return this.pairs.find((p) => p[0] === k)?.[1] ?? null;
  }
  set(k: string, v: string) {
    this.pairs = this.pairs.filter((p) => p[0] !== k);
    this.pairs.push([k, String(v)]);
  }
  has(k: string) {
    return this.pairs.some((p) => p[0] === k);
  }
  toString() {
    return this.pairs.map(([k, v]) => `${encodeURIComponent(k)}=${encodeURIComponent(v)}`).join("&");
  }
}

class URLShim {
  readonly protocol: string;
  readonly hostname: string;
  readonly host: string;
  readonly origin: string;
  readonly pathname: string;
  readonly search: string;
  readonly searchParams: URLSearchParamsShim;
  constructor(url: string, base?: string) {
    const full = /^[a-z]+:\/\//i.test(url) ? url : `${(base ?? "").replace(/\/$/, "")}/${url.replace(/^\//, "")}`;
    const m = /^([a-z]+:)\/\/([^/?#]*)([^?#]*)(\?[^#]*)?/i.exec(full);
    if (!m) throw new TypeError(`Invalid URL: ${url}`);
    this.protocol = m[1];
    this.host = m[2];
    this.hostname = m[2].replace(/:\d+$/, "");
    this.origin = `${m[1]}//${m[2]}`;
    this.pathname = m[3] || "/";
    this.search = m[4] ?? "";
    this.searchParams = new URLSearchParamsShim(this.search);
  }
  toString() {
    return `${this.origin}${this.pathname}${this.search}`;
  }
}

let uuidCounter = 0;

/** Installs what's missing; in node (the freshness test) most of it is there already and stays. */
export function installPolyfills(log: (level: string, text: string) => void) {
  g.TextEncoder ??= TextEncoderShim;
  g.TextDecoder ??= TextDecoderShim;
  g.Headers ??= HeadersShim;
  g.Response ??= ResponseShim;
  g.Request ??= RequestShim;
  g.URL ??= URLShim;
  g.URLSearchParams ??= URLSearchParamsShim;
  g.console ??= {
    log: (...a: unknown[]) => log("log", a.map(String).join(" ")),
    warn: (...a: unknown[]) => log("warn", a.map(String).join(" ")),
    error: (...a: unknown[]) => log("error", a.map(String).join(" ")),
  };
  g.crypto ??= {};
  // Deterministic ids: the mock plans the same way on every run.
  g.crypto.randomUUID ??= () => `00000000-0000-4000-8000-${String(++uuidCounter).padStart(12, "0")}`;
  g.crypto.getRandomValues ??= <T extends Uint8Array>(array: T) => {
    for (let i = 0; i < array.length; i++) array[i] = (i * 31 + 7) & 0xff;
    return array;
  };
  // The mock's provider tokens are fixtures in memory: "sealing" them leaves the bytes as they are.
  g.crypto.subtle ??= {
    importKey: async () => ({}),
    encrypt: async (_algorithm: unknown, _key: unknown, data: Uint8Array) => data.slice().buffer,
    decrypt: async (_algorithm: unknown, _key: unknown, data: Uint8Array) => (data instanceof ArrayBuffer ? data : data.slice().buffer),
  };
  g.btoa ??= (s: string) => {
    const chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let out = "";
    for (let i = 0; i < s.length; i += 3) {
      const [a, b, c] = [s.charCodeAt(i), s.charCodeAt(i + 1), s.charCodeAt(i + 2)];
      const n = (a << 16) | ((b || 0) << 8) | (c || 0);
      out += chars[(n >> 18) & 63]! + chars[(n >> 12) & 63]!;
      out += i + 1 < s.length ? chars[(n >> 6) & 63]! : "=";
      out += i + 2 < s.length ? chars[n & 63]! : "=";
    }
    return out;
  };
  g.atob ??= (s: string) => {
    const chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let out = "";
    let bits = 0;
    let value = 0;
    for (const c of s.replace(/=+$/, "")) {
      value = (value << 6) | chars.indexOf(c);
      bits += 6;
      if (bits >= 8) {
        bits -= 8;
        out += String.fromCharCode((value >> bits) & 0xff);
      }
    }
    return out;
  };
}
