import { vi } from "vitest";

export type Reply = unknown | ((body: unknown, init: RequestInit) => unknown);

/** Stubs fetch with replies keyed `"GET /api/today"` (query ignored); unknown routes 404. Returns the calls seen. */
export function mockApi(routes: Record<string, Reply>) {
  const calls: { method: string; path: string; body: unknown }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn(async (url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const path = url.split("?")[0]!;
      const body = typeof init.body === "string" ? JSON.parse(init.body) : init.body;
      calls.push({ method, path: url, body });
      const key = `${method} ${path}`;
      if (!(key in routes)) return new Response(JSON.stringify({ error: "not_found" }), { status: 404 });
      const reply = routes[key];
      const value = typeof reply === "function" ? (reply as (b: unknown, i: RequestInit) => unknown)(body, init) : reply;
      if (value instanceof Response) return value;
      return new Response(JSON.stringify(value), { status: 200, headers: { "content-type": "application/json" } });
    }),
  );
  return calls;
}
