export interface Env {
  DB: D1Database;
  FIT: R2Bucket;
  /** The world's tiles and manifests (spec/composites/world-tiles.md); the mock has none. */
  WORLD?: R2Bucket;
  KV: KVNamespace;
  /** One Durable Object per rider: the plan's write lock. */
  RIDER_LOCK: DurableObjectNamespace;
  /** The landing page and the web app, built from web/. */
  ASSETS?: Fetcher;
  ZEPHYR_ORIGIN?: string;
  APP_REDIRECT_SCHEME?: string;
  CLERK_PUBLISHABLE_KEY: string;
  /** Local only, honoured on localhost: trust this issuer and inline JWKS instead of Clerk. */
  ZEPHYR_DEV_ISSUER?: string;
  ZEPHYR_DEV_JWKS?: string;
  /** Base64 32-byte AES-GCM key for provider tokens in KV (`openssl rand -base64 32`). */
  TOKEN_ENCRYPTION_KEY?: string;
  STRAVA_CLIENT_ID?: string;
  STRAVA_CLIENT_SECRET?: string;
  STRAVA_WEBHOOK_VERIFY_TOKEN?: string;
  GARMIN_CLIENT_ID?: string;
  GARMIN_CLIENT_SECRET?: string;
  ZWIFT_CLIENT_ID?: string;
  ZWIFT_CLIENT_SECRET?: string;
  ZWIFT_WEBHOOK_SECRET?: string;
  ZWIFT_API_BASE?: string;
  INTERVALS_CLIENT_ID?: string;
  INTERVALS_CLIENT_SECRET?: string;
  /** APNs auth key (.p8 contents), its key id and the Apple team id: secrets; push answers 503 without them. */
  APNS_AUTH_KEY?: string;
  APNS_KEY_ID?: string;
  APNS_TEAM_ID?: string;
  /** The iPhone app's bundle id, `dev.houwert.zephyr` unless set. */
  APNS_TOPIC?: string;
}

/** `pk_(test|live)_<base64("<host>$")>` → `https://<host>`. */
export function frontendApiFromKey(publishableKey: string): string {
  const encoded = publishableKey.replace(/^pk_(test|live)_/, "");
  const host = atob(encoded).replace(/\$$/, "");
  return `https://${host}`;
}

export function originOf(env: Env): string {
  return env.ZEPHYR_ORIGIN || "https://zephyr.houwert.dev";
}

export function appScheme(env: Env): string {
  return env.APP_REDIRECT_SCHEME || "zephyr";
}
