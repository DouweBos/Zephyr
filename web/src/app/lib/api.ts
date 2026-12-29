// Typed calls to the same-origin API, with the session's Bearer token as the apps send it.
import { API_PREFIX } from "@zephyr/api";

export class ApiError extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
    /** The sentence the backend gave for a refusal, if any. */
    readonly reason?: string,
  ) {
    super(reason ?? code);
  }

  /** The request never reached Zephyr: offline, DNS, or the Worker down. */
  get unreachable(): boolean {
    return this.status === 0 || this.status >= 500;
  }
}

type TokenProvider = () => Promise<string | null>;
let tokenProvider: TokenProvider = async () => null;
let onUnauthorized: () => void = () => {};

export function configureApi(opts: { token: TokenProvider; unauthorized: () => void }): void {
  tokenProvider = opts.token;
  onUnauthorized = opts.unauthorized;
}

interface CallOptions {
  method?: string;
  body?: unknown;
  /** Sent as is (a file), with this content type. */
  raw?: { data: Blob | ArrayBuffer; type: string };
  /** Public routes don't need a session. */
  auth?: boolean;
}

export async function api<T>(path: string, opts: CallOptions = {}): Promise<T> {
  const headers: Record<string, string> = { accept: "application/json" };
  if (opts.auth !== false) {
    const token = await tokenProvider();
    if (token) headers.authorization = `Bearer ${token}`;
  }
  let body: BodyInit | undefined;
  if (opts.raw) {
    headers["content-type"] = opts.raw.type;
    body = opts.raw.data;
  } else if (opts.body !== undefined) {
    headers["content-type"] = "application/json";
    body = JSON.stringify(opts.body);
  }
  let res: Response;
  try {
    res = await fetch(`${API_PREFIX}${path}`, { method: opts.method ?? "GET", headers, body, credentials: "same-origin" });
  } catch {
    throw new ApiError(0, "unreachable");
  }
  const text = await res.text();
  let json: unknown = null;
  try {
    json = text ? JSON.parse(text) : null;
  } catch {
    json = null;
  }
  if (!res.ok) {
    const err = (json ?? {}) as { error?: string; reason?: string };
    if (res.status === 401 && opts.auth !== false) onUnauthorized();
    throw new ApiError(res.status, err.error ?? "internal", err.reason);
  }
  return json as T;
}

/** A sentence for the rider from any failure. */
export function failureText(err: unknown): string {
  if (err instanceof ApiError) {
    if (err.reason) return err.reason;
    if (err.status === 0) return "Couldn't reach Zephyr. Check your connection.";
    if (err.code === "rate_limited") return "Too many requests. Try again in a minute.";
    if (err.code === "unauthorized") return "Your session expired. Sign in again.";
    return "Something went wrong at Zephyr's end. Try again.";
  }
  return "Something went wrong. Try again.";
}
