import { HttpError } from "./http";

export interface Limit {
  max: number;
  windowMs: number;
}

const MINUTE = 60 * 1000;

export const LIMITS = {
  perUser: { max: 600, windowMs: 10 * MINUTE },
  authorize: { max: 20, windowMs: 10 * MINUTE },
  publicPerIp: { max: 300, windowMs: 10 * MINUTE },
  webhookPerIp: { max: 3000, windowMs: 10 * MINUTE },
} satisfies Record<string, Limit>;

/**
 * Fixed-window counter in KV. KV is eventually consistent, so this is a soft limit,
 * good enough to stop runaway clients without a D1 write per request.
 */
export async function hit(kv: KVNamespace, name: string, key: string, limit: Limit, now: number): Promise<boolean> {
  const window = Math.floor(now / limit.windowMs);
  const bucket = `rl:${name}:${key}:${window}`;
  const count = Number((await kv.get(bucket)) ?? "0") + 1;
  // KV's minimum TTL is 60 s.
  const ttl = Math.max(60, Math.ceil(((window + 1) * limit.windowMs - now) / 1000));
  await kv.put(bucket, String(count), { expirationTtl: ttl });
  return count <= limit.max;
}

export async function enforce(kv: KVNamespace, name: string, key: string, limit: Limit, now: number): Promise<void> {
  if (!(await hit(kv, name, key, limit, now))) throw new HttpError("rate_limited");
}

export function clientIp(request: Request): string {
  return (
    request.headers.get("cf-connecting-ip") ??
    request.headers.get("x-forwarded-for")?.split(",")[0]?.trim() ??
    "unknown"
  );
}
