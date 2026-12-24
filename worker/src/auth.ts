import { type Env, frontendApiFromKey } from "./env";
import { HttpError, isRecord } from "./http";

export interface ClerkClaims {
  sub: string;
}

const LEEWAY_S = 5;
const JWKS_TTL_MS = 60 * 60 * 1000;
/** Bounds how often a token with an unknown `kid` can make us refetch. */
const JWKS_REFETCH_MIN_MS = 30 * 1000;

interface Jwk {
  kid?: string;
  kty?: string;
  alg?: string;
  n?: string;
  e?: string;
}

const keySets = new Map<string, { keys: Map<string, CryptoKey>; fetchedAt: number }>();

/** Test hook: forget every cached JWKS. */
export function resetJwksCache(): void {
  keySets.clear();
}

async function importJwks(jwks: unknown): Promise<Map<string, CryptoKey>> {
  const keys = new Map<string, CryptoKey>();
  const list = isRecord(jwks) && Array.isArray(jwks.keys) ? jwks.keys : [];
  for (const jwk of list as Jwk[]) {
    if (jwk.kty !== "RSA" || !jwk.kid || !jwk.n || !jwk.e) continue;
    if (jwk.alg && jwk.alg !== "RS256") continue;
    try {
      const key = await crypto.subtle.importKey(
        "jwk",
        { kty: "RSA", n: jwk.n, e: jwk.e, alg: "RS256", ext: true },
        { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
        false,
        ["verify"],
      );
      keys.set(jwk.kid, key);
    } catch {
      // A key we can't import is a key nobody can verify against.
    }
  }
  return keys;
}

async function fetchJwks(url: string): Promise<unknown> {
  const res = await fetch(url, { headers: { accept: "application/json" } });
  if (!res.ok) throw new HttpError("unauthorized");
  return res.json();
}

async function keyFor(issuer: string, kid: string, inlineJwks: string | undefined, now: number) {
  if (inlineJwks) return (await importJwks(JSON.parse(inlineJwks))).get(kid) ?? null;
  const cached = keySets.get(issuer);
  const fresh = cached && now - cached.fetchedAt < JWKS_TTL_MS;
  if (fresh && cached.keys.has(kid)) return cached.keys.get(kid)!;
  if (cached && fresh && now - cached.fetchedAt < JWKS_REFETCH_MIN_MS) return null;
  const keys = await importJwks(await fetchJwks(`${issuer}/.well-known/jwks.json`));
  keySets.set(issuer, { keys, fetchedAt: now });
  return keys.get(kid) ?? null;
}

export function b64urlDecode(segment: string): Uint8Array | null {
  if (!/^[A-Za-z0-9_-]*$/.test(segment)) return null;
  const std = segment.replace(/-/g, "+").replace(/_/g, "/");
  const padded = std.padEnd(Math.ceil(std.length / 4) * 4, "=");
  try {
    const binary = atob(padded);
    const out = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i += 1) out[i] = binary.charCodeAt(i);
    return out;
  } catch {
    return null;
  }
}

function decodeSegment(segment: string): Record<string, unknown> | null {
  const bytes = b64urlDecode(segment);
  if (!bytes) return null;
  try {
    const value = JSON.parse(new TextDecoder().decode(bytes));
    return isRecord(value) ? value : null;
  } catch {
    return null;
  }
}

export interface ClerkVerifyOptions {
  issuer: string;
  /** Inline JWKS JSON instead of fetching `${issuer}/.well-known/jwks.json`. */
  inlineJwks?: string;
  now?: number;
}

export async function verifyClerkJwt(token: string, opts: ClerkVerifyOptions): Promise<ClerkClaims> {
  const now = opts.now ?? Date.now();
  const parts = token.split(".");
  if (parts.length !== 3) throw new HttpError("unauthorized");
  const header = decodeSegment(parts[0]);
  const payload = decodeSegment(parts[1]);
  const sig = b64urlDecode(parts[2]);
  if (!header || !payload || !sig) throw new HttpError("unauthorized");
  if (header.alg !== "RS256" || typeof header.kid !== "string") throw new HttpError("unauthorized");
  const key = await keyFor(opts.issuer, header.kid, opts.inlineJwks, now);
  if (!key) throw new HttpError("unauthorized");
  const ok = await crypto.subtle.verify(
    "RSASSA-PKCS1-v1_5",
    key,
    sig,
    new TextEncoder().encode(`${parts[0]}.${parts[1]}`),
  );
  if (!ok) throw new HttpError("unauthorized");

  const nowS = now / 1000;
  if (payload.iss !== opts.issuer) throw new HttpError("unauthorized");
  if (typeof payload.exp !== "number" || payload.exp + LEEWAY_S < nowS) throw new HttpError("unauthorized");
  if (typeof payload.nbf === "number" && payload.nbf - LEEWAY_S > nowS) throw new HttpError("unauthorized");
  if (typeof payload.sub !== "string" || payload.sub.length === 0) throw new HttpError("unauthorized");
  return { sub: payload.sub };
}

function isLocalhost(url: URL): boolean {
  return url.hostname === "localhost" || url.hostname === "127.0.0.1";
}

/** The issuer to trust: Clerk's, or the dev override when serving on localhost. */
export function clerkOptions(env: Env, url: URL): ClerkVerifyOptions {
  if (env.ZEPHYR_DEV_ISSUER && isLocalhost(url)) {
    return { issuer: env.ZEPHYR_DEV_ISSUER, inlineJwks: env.ZEPHYR_DEV_JWKS };
  }
  if (!env.CLERK_PUBLISHABLE_KEY) throw new HttpError("unauthorized");
  return { issuer: frontendApiFromKey(env.CLERK_PUBLISHABLE_KEY) };
}

export function bearerToken(request: Request): string | null {
  const match = request.headers.get("authorization")?.match(/^Bearer\s+(\S+)$/i);
  return match ? match[1] : null;
}

export async function authenticate(request: Request, env: Env, url: URL): Promise<string> {
  const token = bearerToken(request);
  if (!token) throw new HttpError("unauthorized");
  const claims = await verifyClerkJwt(token, clerkOptions(env, url));
  return claims.sub;
}
