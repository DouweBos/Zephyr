import { HttpError } from "./http";

/** Stored values look like `v1:<iv b64>:<ciphertext b64>`, AES-256-GCM with a fresh 12-byte IV per write. */
const PREFIX = "v1";

const keys = new Map<string, Promise<CryptoKey>>();

function importKey(secret: string | undefined): Promise<CryptoKey> {
  if (!secret) throw new HttpError("internal", "TOKEN_ENCRYPTION_KEY is not set");
  let key = keys.get(secret);
  if (!key) {
    const raw = fromBase64(secret);
    if (raw.byteLength !== 32) throw new HttpError("internal", "TOKEN_ENCRYPTION_KEY must be 32 bytes, base64");
    key = crypto.subtle.importKey("raw", raw, "AES-GCM", false, ["encrypt", "decrypt"]);
    keys.set(secret, key);
  }
  return key;
}

export async function seal(secret: string | undefined, plaintext: string, context: string): Promise<string> {
  const key = await importKey(secret);
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const data = new TextEncoder().encode(plaintext);
  const ct = await crypto.subtle.encrypt({ name: "AES-GCM", iv, additionalData: encode(context) }, key, data);
  return `${PREFIX}:${toBase64(iv)}:${toBase64(new Uint8Array(ct))}`;
}

/** `context` is bound as associated data, so a value copied to another key fails to open. */
export async function open(secret: string | undefined, sealed: string, context: string): Promise<string> {
  const [prefix, iv, ct] = sealed.split(":");
  if (prefix !== PREFIX || !iv || !ct) throw new HttpError("internal", "unreadable sealed value");
  const key = await importKey(secret);
  const plain = await crypto.subtle.decrypt(
    { name: "AES-GCM", iv: fromBase64(iv), additionalData: encode(context) },
    key,
    fromBase64(ct),
  );
  return new TextDecoder().decode(plain);
}

const encode = (text: string) => new TextEncoder().encode(text);

function toBase64(bytes: Uint8Array): string {
  let binary = "";
  for (const b of bytes) binary += String.fromCharCode(b);
  return btoa(binary);
}

function fromBase64(text: string): Uint8Array {
  return Uint8Array.from(atob(text), (c) => c.charCodeAt(0));
}
