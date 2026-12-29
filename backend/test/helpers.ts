import { generateKeyPairSync, sign } from "node:crypto";
import type { Env } from "../src/env";
import { handleRequest } from "../src/router";
import { createD1 } from "./d1";
import { MemoryKV, MemoryR2, riderLocks } from "./fakes";

export const ISSUER = "https://clerk.test.local";
export const BASE = "http://localhost:8787";

export interface Issuer {
  jwks: { keys: Record<string, unknown>[] };
  mint: (claims: Record<string, unknown>, kid?: string) => string;
}

/** A locally minted RS256 issuer, trusted via the dev issuer + inline JWKS. */
export function makeIssuer(kid = "test-key"): Issuer {
  const { privateKey, publicKey } = generateKeyPairSync("rsa", { modulusLength: 2048 });
  const jwk = publicKey.export({ format: "jwk" });
  const b64url = (v: string | Buffer) => Buffer.from(v).toString("base64url");
  return {
    jwks: { keys: [{ ...jwk, kid, alg: "RS256", use: "sig" }] },
    mint(claims, useKid = kid) {
      const header = b64url(JSON.stringify({ alg: "RS256", kid: useKid, typ: "JWT" }));
      const nowS = Math.floor(Date.now() / 1000);
      const payload = b64url(JSON.stringify({ iss: ISSUER, iat: nowS, nbf: nowS, exp: nowS + 60, ...claims }));
      const sig = sign("sha256", Buffer.from(`${header}.${payload}`), privateKey);
      return `${header}.${payload}.${b64url(sig)}`;
    },
  };
}

export interface CallOptions {
  body?: unknown;
  raw?: BodyInit;
  token?: string;
  ip?: string;
  headers?: Record<string, string>;
}

export interface CallResult {
  status: number;
  headers: Headers;
  json: any;
  bytes: Uint8Array;
}

export const TEST_TOKEN_KEY = btoa(String.fromCharCode(...Array.from({ length: 32 }, (_, i) => i)));

export function makeService(overrides: Partial<Env> = {}) {
  const issuer = makeIssuer();
  const kv = new MemoryKV();
  const r2 = new MemoryR2();
  const env = {
    DB: createD1(),
    KV: kv as unknown as KVNamespace,
    FIT: r2 as unknown as R2Bucket,
    CLERK_PUBLISHABLE_KEY: "pk_test_Y2xlcmsudGVzdC5sb2NhbCQ",
    ZEPHYR_DEV_ISSUER: ISSUER,
    ZEPHYR_DEV_JWKS: JSON.stringify(issuer.jwks),
    ZEPHYR_ORIGIN: "https://zephyr.houwert.dev",
    APP_REDIRECT_SCHEME: "zephyr",
    TOKEN_ENCRYPTION_KEY: TEST_TOKEN_KEY,
    STRAVA_CLIENT_ID: "123",
    STRAVA_CLIENT_SECRET: "strava-secret",
    STRAVA_WEBHOOK_VERIFY_TOKEN: "verify-me",
    GARMIN_CLIENT_ID: "garmin-id",
    GARMIN_CLIENT_SECRET: "garmin-secret",
    ZWIFT_CLIENT_ID: "zwift-id",
    ZWIFT_CLIENT_SECRET: "zwift-secret",
    ZWIFT_WEBHOOK_SECRET: "zwift-hook",
    ZWIFT_API_BASE: "https://zwift.test",
    INTERVALS_CLIENT_ID: "icu-id",
    INTERVALS_CLIENT_SECRET: "icu-secret",
    ...overrides,
  } as Env;
  env.RIDER_LOCK ??= riderLocks(env);
  const pending: Promise<unknown>[] = [];
  const token = (sub = "user_1") => issuer.mint({ sub });
  return {
    env,
    issuer,
    kv,
    r2,
    token,
    async settle() {
      await Promise.allSettled(pending.splice(0));
    },
    async call(method: string, path: string, opts: CallOptions = {}): Promise<CallResult> {
      const headers: Record<string, string> = { "cf-connecting-ip": opts.ip ?? "203.0.113.7", ...opts.headers };
      if (opts.token) headers.authorization = `Bearer ${opts.token}`;
      let body: BodyInit | undefined = opts.raw;
      if (opts.body !== undefined) {
        body = JSON.stringify(opts.body);
        headers["content-type"] = "application/json";
      }
      const res = await handleRequest(
        new Request(`${BASE}${path}`, { method, headers, body, redirect: "manual" }),
        env,
        (p) => pending.push(p),
      );
      const bytes = new Uint8Array(await res.arrayBuffer());
      const text = new TextDecoder().decode(bytes);
      let json: unknown = null;
      try {
        json = text ? JSON.parse(text) : null;
      } catch {
        json = null;
      }
      return { status: res.status, headers: res.headers, json, bytes };
    },
  };
}

export type Service = ReturnType<typeof makeService>;
