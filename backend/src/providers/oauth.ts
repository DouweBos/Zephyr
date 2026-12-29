import { HttpError } from "../http";

/** POSTs an `application/x-www-form-urlencoded` body and returns parsed JSON, or a provider_error. */
export async function postForm(url: string, form: Record<string, string>, headers: Record<string, string> = {}) {
  const res = await fetch(url, {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded", accept: "application/json", ...headers },
    body: new URLSearchParams(form).toString(),
  });
  if (!res.ok) throw new HttpError("provider_error", `${url} ${res.status}`);
  return (await res.json()) as Record<string, unknown>;
}

export async function getJson(url: string, accessToken: string): Promise<unknown> {
  const res = await fetch(url, { headers: { authorization: `Bearer ${accessToken}`, accept: "application/json" } });
  if (res.status === 404) throw new HttpError("not_found");
  if (!res.ok) throw new HttpError("provider_error", `${url} ${res.status}`);
  return res.json();
}

export function b64url(bytes: Uint8Array): string {
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

export function randomToken(bytes = 32): string {
  return b64url(crypto.getRandomValues(new Uint8Array(bytes)));
}

export async function pkceChallenge(verifier: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(verifier));
  return b64url(new Uint8Array(digest));
}

export function expiresAtFrom(body: Record<string, unknown>, now = Date.now()): number {
  if (typeof body.expires_at === "number") return body.expires_at * 1000;
  const inSec = typeof body.expires_in === "number" ? body.expires_in : 3600;
  return now + inSec * 1000;
}

export async function hmacSha256Hex(secret: string, body: ArrayBuffer | Uint8Array): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sig = new Uint8Array(await crypto.subtle.sign("HMAC", key, body));
  return [...sig].map((b) => b.toString(16).padStart(2, "0")).join("");
}

/** Constant-time compare so the webhook signature check doesn't leak a prefix. */
export function timingSafeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i += 1) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}
