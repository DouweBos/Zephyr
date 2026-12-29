export type ErrorCode =
  | "bad_request"
  | "unauthorized"
  | "not_found"
  | "conflict"
  | "too_large"
  | "rate_limited"
  | "internal"
  | "not_implemented"
  | "provider_error"
  | "unavailable";

const STATUS: Record<ErrorCode, number> = {
  bad_request: 400,
  unauthorized: 401,
  not_found: 404,
  conflict: 409,
  too_large: 413,
  rate_limited: 429,
  internal: 500,
  not_implemented: 501,
  provider_error: 502,
  unavailable: 503,
};

/** Thrown anywhere in a handler; the router turns it into `{ error }`. */
export class HttpError extends Error {
  constructor(readonly code: ErrorCode, message?: string) {
    super(message ?? code);
  }

  get status(): number {
    return STATUS[this.code];
  }
}

export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json", "cache-control": "no-store" },
  });
}

export function errorResponse(err: HttpError): Response {
  return json({ error: err.code }, err.status);
}

export function redirect(location: string): Response {
  return new Response(null, { status: 302, headers: { location, "cache-control": "no-store" } });
}

export const MAX_JSON_BYTES = 2 * 1024 * 1024;

export async function readJson(request: Request, max = MAX_JSON_BYTES): Promise<unknown> {
  const declared = Number(request.headers.get("content-length") ?? "0");
  if (declared > max) throw new HttpError("too_large");
  const buf = await request.arrayBuffer();
  if (buf.byteLength > max) throw new HttpError("too_large");
  if (buf.byteLength === 0) throw new HttpError("bad_request");
  try {
    return JSON.parse(new TextDecoder().decode(buf));
  } catch {
    throw new HttpError("bad_request");
  }
}

export function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}
